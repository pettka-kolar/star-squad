# res://scripts/persistence/save_manager.gd
# Versioned JSON Save/Load Manager for Project Star Squad (GDD v1.1).
# Strictly separates two files:
#   - profile.json    (PersistentProfile: locale, career stats, trophies, veteran roster ONLY)
#   - active_run.json (ActiveRunState: full in-progress campaign snapshot)
class_name SaveManager
extends RefCounted

const SAVE_VERSION: int = 1
const BUNDLE_VERSION: int = 1
const BUNDLE_GAME_ID: String = "project_star_squad"
const MAX_SAVE_SLOTS: int = 3
const PROFILE_FILENAME: String = "profile.json"
const ACTIVE_RUN_FILENAME: String = "active_run.json"

var save_dir: String = "user://saves"
var active_slot: int = 1


func _init(p_save_dir: String = "user://saves") -> void:
	save_dir = p_save_dir


func _profile_path() -> String:
	return save_dir.path_join(PROFILE_FILENAME)


func _slot_path(slot: int) -> String:
	var s: int = clampi(slot, 1, MAX_SAVE_SLOTS)
	if s == 1:
		return save_dir.path_join(ACTIVE_RUN_FILENAME)
	return save_dir.path_join("active_run_slot%d.json" % s)


func _active_run_path() -> String:
	return _slot_path(active_slot)


func set_active_slot(slot: int) -> void:
	active_slot = clampi(slot, 1, MAX_SAVE_SLOTS)


func get_active_slot() -> int:
	return active_slot


func has_slot(slot: int) -> bool:
	return FileAccess.file_exists(_slot_path(slot))


func load_slot(slot: int) -> Dictionary:
	return _read_json_safe(_slot_path(slot))


func save_slot(slot: int, run_state: RunState) -> bool:
	if run_state == null:
		return false
	var payload: Dictionary = run_state.to_save_dict()
	payload["save_version"] = SAVE_VERSION
	return _write_json_atomic(_slot_path(slot), payload)


func delete_slot(slot: int) -> bool:
	var p: String = _slot_path(slot)
	if FileAccess.file_exists(p):
		_delete_file_if_exists(p)
		return true
	return false


func get_slot_preview(slot: int) -> Dictionary:
	var s: int = clampi(slot, 1, MAX_SAVE_SLOTS)
	if not has_slot(s):
		return {"exists": false, "slot": s}
	var res: Dictionary = load_slot(s)
	if not bool(res.get("ok", false)):
		return {"exists": false, "slot": s}
	var data: Dictionary = res["data"] as Dictionary
	var stats: Dictionary = data.get("run_stats", {}) as Dictionary
	return {
		"exists": true,
		"slot": s,
		"difficulty_tier": str(data.get("difficulty_tier", "cadet")),
		"game_hours": float(data.get("game_hours", 0.0)),
		"credits": int(data.get("credits", 0)),
		"alien_control": int(data.get("alien_control", 0)),
		"missions_won": int(stats.get("missions_won", 0)),
	}


func get_all_slot_previews() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for s: int in range(1, MAX_SAVE_SLOTS + 1):
		out.append(get_slot_preview(s))
	return out


func has_profile() -> bool:
	return FileAccess.file_exists(_profile_path())


func has_active_run() -> bool:
	return FileAccess.file_exists(_active_run_path())


static func create_default_settings() -> Dictionary:
	return {
		"muted": false,
		"sfx_volume": 0.85,
		"music_volume": 0.45,
		"voice_volume": 0.95,
		"voice_enabled": true,
		"screen_shake_enabled": true,
		"show_challenge_comics": true,
	}


static func create_default_tutorial() -> Dictionary:
	return {
		"enabled": true,
		"seen_steps": [],
	}


static func create_default_profile() -> Dictionary:
	var rs := RunState.new()
	var solds: Array[Dictionary] = []
	for s: Dictionary in rs.persistent_soldiers:
		solds.append(sanitize_persistent_soldier(s))
	var pilots: Array[Dictionary] = []
	for p: Dictionary in rs.persistent_pilots:
		pilots.append(sanitize_persistent_pilot(p))
	return {
		"save_version": SAVE_VERSION,
		"preferred_locale": "default",
		"runs_started": 0,
		"runs_won": 0,
		"runs_lost": 0,
		"completed_difficulties": [],
		"discovered_endings": [],
		"persistent_soldiers": solds,
		"persistent_pilots": pilots,
		"settings": create_default_settings(),
		"tutorial": create_default_tutorial(),
	}


static func sanitize_persistent_soldier(src: Dictionary) -> Dictionary:
	var attrs: Dictionary = {}
	var raw_attrs: Dictionary = src.get("attributes", {}) as Dictionary
	for k: Variant in raw_attrs:
		attrs[str(k)] = int(raw_attrs[k])
	var unlocked: Array[String] = []
	for sk: Variant in src.get("unlocked_skills", []):
		var sid: String = str(sk)
		if not unlocked.has(sid):
			unlocked.append(sid)
	var equipped: Array[String] = []
	for eq: Variant in src.get("equipped_skills", []):
		var eid: String = str(eq)
		if not equipped.has(eid):
			equipped.append(eid)
	var eq_passives: Array[String] = []
	for ep: Variant in src.get("equipped_passives", []):
		var epid: String = str(ep)
		if not eq_passives.has(epid):
			eq_passives.append(epid)
	return {
		"id": str(src.get("id", "")),
		"name": str(src.get("name", "")),
		"gender": str(src.get("gender", "m")),
		"role": str(src.get("role", "assault")),
		"role_key": str(src.get("role_key", "")),
		"xp": int(src.get("xp", 0)),
		"attributes": attrs,
		"unlocked_skills": unlocked,
		"equipped_skills": equipped,
		"equipped_passives": eq_passives,
	}


static func sanitize_persistent_pilot(src: Dictionary) -> Dictionary:
	var attrs: Dictionary = {}
	var raw_attrs: Dictionary = src.get("attributes", {}) as Dictionary
	for k: Variant in raw_attrs:
		attrs[str(k)] = int(raw_attrs[k])
	var unlocked: Array[String] = []
	for sk: Variant in src.get("unlocked_skills", []):
		var sid: String = str(sk)
		var mapped: String = str(RunState.LEGACY_PILOT_SKILL_MAP.get(sid, sid))
		if not unlocked.has(mapped):
			unlocked.append(mapped)
	for def_sk: String in ["pilot_laser_burst", "pilot_evasive_pass", "pilot_sensor_lock"]:
		if not unlocked.has(def_sk):
			unlocked.append(def_sk)
	var equipped: Array[String] = []
	for eq: Variant in src.get("equipped_skills", []):
		var esid: String = str(eq)
		var emapped: String = str(RunState.LEGACY_PILOT_SKILL_MAP.get(esid, esid))
		if not equipped.has(emapped):
			equipped.append(emapped)
	if equipped.is_empty():
		equipped = ["pilot_laser_burst", "pilot_evasive_pass", "pilot_sensor_lock"]
	var eq_passives: Array[String] = []
	for ep: Variant in src.get("equipped_passives", []):
		var epid: String = str(ep)
		if not eq_passives.has(epid):
			eq_passives.append(epid)
	return {
		"id": str(src.get("id", "")),
		"name": str(src.get("name", "")),
		"gender": str(src.get("gender", "m")),
		"xp": int(src.get("xp", 0)),
		"attributes": attrs,
		"unlocked_skills": unlocked,
		"equipped_skills": equipped,
		"equipped_passives": eq_passives,
	}


func load_profile() -> Dictionary:
	var res: Dictionary = _read_json_safe(_profile_path())
	if not bool(res.get("ok", false)):
		return res
	var raw: Dictionary = res["data"] as Dictionary
	return {"ok": true, "profile": _normalize_profile(raw)}


func load_or_create_profile() -> Dictionary:
	var res: Dictionary = load_profile()
	if bool(res.get("ok", false)):
		return res["profile"] as Dictionary
	return create_default_profile()


func save_profile(profile: Dictionary) -> bool:
	var clean: Dictionary = _normalize_profile(profile)
	clean["save_version"] = SAVE_VERSION
	return _write_json_atomic(_profile_path(), clean)


func load_active_run() -> Dictionary:
	return _read_json_safe(_active_run_path())


func save_active_run(run_state: RunState) -> bool:
	if run_state == null:
		return false
	var payload: Dictionary = run_state.to_save_dict()
	payload["save_version"] = SAVE_VERSION
	return _write_json_atomic(_active_run_path(), payload)


func get_active_run_preview() -> Dictionary:
	return get_slot_preview(active_slot)


func sync_roster_to_profile(profile: Dictionary, run_state: RunState) -> Dictionary:
	var updated: Dictionary = _normalize_profile(profile)
	if run_state == null:
		return updated

	var p_soldiers: Array = updated.get("persistent_soldiers", []) as Array
	for src_s: Dictionary in run_state.persistent_soldiers:
		_merge_unit_into_list(p_soldiers, sanitize_persistent_soldier(src_s), false)
	for run_s: Dictionary in run_state.soldiers:
		_merge_unit_into_list(p_soldiers, sanitize_persistent_soldier(run_s), false)
	updated["persistent_soldiers"] = p_soldiers

	var p_pilots: Array = updated.get("persistent_pilots", []) as Array
	for src_p: Dictionary in run_state.persistent_pilots:
		_merge_unit_into_list(p_pilots, sanitize_persistent_pilot(src_p), true)
	for run_p: Dictionary in run_state.pilots:
		_merge_unit_into_list(p_pilots, sanitize_persistent_pilot(run_p), true)
	updated["persistent_pilots"] = p_pilots

	return updated


func record_run_outcome(profile: Dictionary, outcome_info: Dictionary, run_state: RunState) -> Dictionary:
	var updated: Dictionary = sync_roster_to_profile(profile, run_state)
	var is_victory: bool = bool(outcome_info.get("is_victory", false))
	var ending_id: String = str(outcome_info.get("ending_id", ""))
	var is_new_ending: bool = false
	var is_new_difficulty: bool = false

	if is_victory:
		updated["runs_won"] = int(updated.get("runs_won", 0)) + 1
		var endings: Array = updated.get("discovered_endings", []) as Array
		if not ending_id.is_empty() and not endings.has(ending_id):
			endings.append(ending_id)
			is_new_ending = true
		updated["discovered_endings"] = endings

		var diff_id: String = run_state.difficulty_tier if run_state != null else "cadet"
		var diffs: Array = updated.get("completed_difficulties", []) as Array
		if not diff_id.is_empty() and not diffs.has(diff_id):
			diffs.append(diff_id)
			is_new_difficulty = true
		updated["completed_difficulties"] = diffs
	else:
		updated["runs_lost"] = int(updated.get("runs_lost", 0)) + 1

	save_profile(updated)
	delete_active_run()
	return {
		"profile": updated,
		"is_new_ending": is_new_ending,
		"is_new_difficulty": is_new_difficulty,
	}


func delete_active_run() -> void:
	_delete_file_if_exists(_active_run_path())


func reset_profile() -> void:
	_delete_file_if_exists(_profile_path())
	for s: int in range(1, MAX_SAVE_SLOTS + 1):
		_delete_file_if_exists(_slot_path(s))


func clear_all_saves() -> void:
	reset_profile()


func export_save_bundle() -> Dictionary:
	var profile_data: Dictionary = load_or_create_profile()
	var active_data: Variant = null
	var run_res: Dictionary = load_active_run()
	if bool(run_res.get("ok", false)):
		active_data = (run_res["data"] as Dictionary).duplicate(true)
	return {
		"bundle_version": BUNDLE_VERSION,
		"game": BUNDLE_GAME_ID,
		"exported_at_unix": int(Time.get_unix_time_from_system()),
		"profile": profile_data,
		"active_run": active_data,
	}


func export_save_bundle_json() -> String:
	return JSON.stringify(export_save_bundle(), "\t")


func import_save_bundle_json(raw_json: String) -> Dictionary:
	var trimmed: String = raw_json.strip_edges()
	if trimmed.is_empty():
		return {"ok": false, "error": "empty"}

	var json := JSON.new()
	var err: int = json.parse(trimmed)
	if err != OK:
		return {"ok": false, "error": "corrupt_json"}
	if typeof(json.data) != TYPE_DICTIONARY:
		return {"ok": false, "error": "invalid_root"}

	var bundle: Dictionary = json.data as Dictionary
	if int(bundle.get("bundle_version", -1)) != BUNDLE_VERSION:
		return {"ok": false, "error": "unsupported_bundle_version"}
	if str(bundle.get("game", "")) != BUNDLE_GAME_ID:
		return {"ok": false, "error": "wrong_game"}
	if not bundle.has("profile") or typeof(bundle["profile"]) != TYPE_DICTIONARY:
		return {"ok": false, "error": "missing_profile"}

	var has_run: bool = false
	var incoming_run: Dictionary = {}
	if bundle.has("active_run") and bundle["active_run"] != null:
		if typeof(bundle["active_run"]) != TYPE_DICTIONARY:
			return {"ok": false, "error": "invalid_active_run"}
		incoming_run = (bundle["active_run"] as Dictionary).duplicate(true)
		var run_ver: int = int(incoming_run.get("save_version", -1))
		if run_ver != SAVE_VERSION:
			return {"ok": false, "error": "unsupported_run_version"}
		has_run = true

	var clean_profile: Dictionary = _normalize_profile(bundle["profile"] as Dictionary)
	if not save_profile(clean_profile):
		return {"ok": false, "error": "write_profile_failed"}

	if has_run:
		incoming_run["save_version"] = SAVE_VERSION
		if not _write_json_atomic(_active_run_path(), incoming_run):
			return {"ok": false, "error": "write_run_failed"}
	else:
		delete_active_run()

	return {"ok": true, "has_active_run": has_run}


func write_desktop_export_backup(json_text: String) -> String:
	var abs_dir: String = ProjectSettings.globalize_path(save_dir)
	var mk_err: int = DirAccess.make_dir_recursive_absolute(abs_dir)
	if mk_err != OK and not DirAccess.dir_exists_absolute(abs_dir):
		return ""
	var backup_path: String = save_dir.path_join("star_squad_backup.json")
	var file := FileAccess.open(backup_path, FileAccess.WRITE)
	if file == null:
		return ""
	file.store_string(json_text)
	file.flush()
	file.close()
	return ProjectSettings.globalize_path(backup_path)


# ------------------------------------------------------------------------------
# Internal Helpers
# ------------------------------------------------------------------------------

func _merge_unit_into_list(target_list: Array, incoming: Dictionary, is_pilot: bool) -> void:
	var uid: String = str(incoming.get("id", ""))
	if uid.is_empty():
		return
	var found_idx: int = -1
	for i: int in range(target_list.size()):
		if str((target_list[i] as Dictionary).get("id", "")) == uid:
			found_idx = i
			break
	if found_idx == -1:
		target_list.append(incoming)
		return

	var dest: Dictionary = target_list[found_idx] as Dictionary
	dest["name"] = str(incoming.get("name", dest.get("name", uid)))
	dest["gender"] = str(incoming.get("gender", dest.get("gender", "m")))
	dest["xp"] = maxi(int(dest.get("xp", 0)), int(incoming.get("xp", 0)))

	var d_attrs: Dictionary = dest.get("attributes", {}) as Dictionary
	var i_attrs: Dictionary = incoming.get("attributes", {}) as Dictionary
	for k: Variant in i_attrs:
		var ks: String = str(k)
		d_attrs[ks] = maxi(int(d_attrs.get(ks, 1)), int(i_attrs[k]))
	dest["attributes"] = d_attrs

	var d_skills: Array = dest.get("unlocked_skills", []) as Array
	for sk: Variant in incoming.get("unlocked_skills", []):
		var sid: String = str(sk)
		if not d_skills.has(sid):
			d_skills.append(sid)
	dest["unlocked_skills"] = d_skills

	if not is_pilot:
		dest["role"] = str(incoming.get("role", dest.get("role", "assault")))
		dest["role_key"] = str(incoming.get("role_key", dest.get("role_key", "")))
	if incoming.has("equipped_skills"):
		var eq: Array[String] = []
		for e: Variant in incoming.get("equipped_skills", []):
			var eid: String = str(e)
			if not eq.has(eid):
				eq.append(eid)
		dest["equipped_skills"] = eq
	if incoming.has("equipped_passives"):
		var ep_list: Array[String] = []
		for ep: Variant in incoming.get("equipped_passives", []):
			var epid: String = str(ep)
			if not ep_list.has(epid):
				ep_list.append(epid)
		dest["equipped_passives"] = ep_list
	target_list[found_idx] = dest


func _normalize_profile(raw: Dictionary) -> Dictionary:
	var fallback: Dictionary = create_default_profile()
	var pref_loc: String = str(raw.get("preferred_locale", "default"))
	if not ["default", "en", "cs"].has(pref_loc):
		pref_loc = "default"

	var completed: Array[String] = []
	for d: Variant in raw.get("completed_difficulties", []):
		var ds: String = str(d)
		if not completed.has(ds):
			completed.append(ds)

	var endings: Array[String] = []
	for e: Variant in raw.get("discovered_endings", []):
		var es: String = str(e)
		if not endings.has(es):
			endings.append(es)

	var solds: Array[Dictionary] = []
	var raw_solds: Array = raw.get("persistent_soldiers", []) as Array
	if raw_solds.is_empty():
		for ds_item: Dictionary in fallback["persistent_soldiers"]:
			solds.append(ds_item.duplicate(true))
	else:
		for s_var: Variant in raw_solds:
			if typeof(s_var) == TYPE_DICTIONARY:
				solds.append(sanitize_persistent_soldier(s_var as Dictionary))

	var pilots: Array[Dictionary] = []
	var raw_pilots: Array = raw.get("persistent_pilots", []) as Array
	if raw_pilots.is_empty():
		for dp_item: Dictionary in fallback["persistent_pilots"]:
			pilots.append(dp_item.duplicate(true))
	else:
		for p_var: Variant in raw_pilots:
			if typeof(p_var) == TYPE_DICTIONARY:
				pilots.append(sanitize_persistent_pilot(p_var as Dictionary))

	var def_settings: Dictionary = create_default_settings()
	var raw_settings_var: Variant = raw.get("settings", {})
	var raw_settings: Dictionary = raw_settings_var as Dictionary if typeof(raw_settings_var) == TYPE_DICTIONARY else {}
	var clean_settings: Dictionary = {
		"muted": bool(raw_settings.get("muted", def_settings["muted"])),
		"sfx_volume": clampf(float(raw_settings.get("sfx_volume", def_settings["sfx_volume"])), 0.0, 1.0),
		"music_volume": clampf(float(raw_settings.get("music_volume", def_settings["music_volume"])), 0.0, 1.0),
		"voice_volume": clampf(float(raw_settings.get("voice_volume", def_settings["voice_volume"])), 0.0, 1.0),
		"voice_enabled": bool(raw_settings.get("voice_enabled", def_settings["voice_enabled"])),
		"screen_shake_enabled": bool(raw_settings.get("screen_shake_enabled", def_settings["screen_shake_enabled"])),
		"show_challenge_comics": bool(raw_settings.get("show_challenge_comics", def_settings["show_challenge_comics"])),
	}

	var def_tut: Dictionary = create_default_tutorial()
	var raw_tut_var: Variant = raw.get("tutorial", {})
	var raw_tut: Dictionary = raw_tut_var as Dictionary if typeof(raw_tut_var) == TYPE_DICTIONARY else {}
	var seen_steps: Array[String] = []
	for rs_item: Variant in raw_tut.get("seen_steps", []):
		var sid: String = str(rs_item)
		if not sid.is_empty() and not seen_steps.has(sid):
			seen_steps.append(sid)
	var clean_tutorial: Dictionary = {
		"enabled": bool(raw_tut.get("enabled", def_tut["enabled"])),
		"seen_steps": seen_steps,
	}

	return {
		"save_version": SAVE_VERSION,
		"preferred_locale": pref_loc,
		"runs_started": int(raw.get("runs_started", 0)),
		"runs_won": int(raw.get("runs_won", 0)),
		"runs_lost": int(raw.get("runs_lost", 0)),
		"completed_difficulties": completed,
		"discovered_endings": endings,
		"persistent_soldiers": solds,
		"persistent_pilots": pilots,
		"settings": clean_settings,
		"tutorial": clean_tutorial,
	}


func _write_json_atomic(path: String, payload: Dictionary) -> bool:
	var abs_dir: String = ProjectSettings.globalize_path(save_dir)
	var mk_err: int = DirAccess.make_dir_recursive_absolute(abs_dir)
	if mk_err != OK and not DirAccess.dir_exists_absolute(abs_dir):
		push_warning("SaveManager: Could not create save dir %s (err=%d)" % [abs_dir, mk_err])
		return false

	var serialized: String = JSON.stringify(payload, "\t")
	# On Web (Emscripten IDBFS), atomic temp rename can fail; write directly.
	if OS.has_feature("web"):
		var direct_file := FileAccess.open(path, FileAccess.WRITE)
		if direct_file == null:
			push_warning("SaveManager: Failed direct Web write to %s" % path)
			return false
		direct_file.store_string(serialized)
		direct_file.flush()
		direct_file.close()
		return true

	var tmp_path: String = path + ".tmp"
	var file := FileAccess.open(tmp_path, FileAccess.WRITE)
	if file == null:
		push_warning("SaveManager: Failed to open temp file for writing: %s" % tmp_path)
		return false
	file.store_string(serialized)
	file.flush()
	file.close()

	var abs_tmp: String = ProjectSettings.globalize_path(tmp_path)
	var abs_target: String = ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(abs_target)
	var ren_err: int = DirAccess.rename_absolute(abs_tmp, abs_target)
	if ren_err != OK:
		push_warning("SaveManager: Failed atomic rename %s -> %s (err=%d)" % [abs_tmp, abs_target, ren_err])
		if FileAccess.file_exists(tmp_path):
			DirAccess.remove_absolute(abs_tmp)
		return false
	return true


func _read_json_safe(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "error": "missing"}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning("SaveManager: Failed to open save file for reading: %s" % path)
		return {"ok": false, "error": "open_failed"}
	var text: String = file.get_as_text()
	file.close()

	var json := JSON.new()
	var err: int = json.parse(text)
	if err != OK:
		push_warning("SaveManager: Corrupt JSON in %s (line %d: %s)" % [path, json.get_error_line(), json.get_error_message()])
		return {"ok": false, "error": "corrupt_json"}

	if typeof(json.data) != TYPE_DICTIONARY:
		push_warning("SaveManager: Expected root JSON object in %s" % path)
		return {"ok": false, "error": "invalid_root"}

	var data: Dictionary = json.data as Dictionary
	var ver: int = int(data.get("save_version", -1))
	if ver != SAVE_VERSION:
		push_warning("SaveManager: Unsupported save_version %d in %s (expected %d)" % [ver, path, SAVE_VERSION])
		return {"ok": false, "error": "unsupported_version"}

	return {"ok": true, "data": data}


func _delete_file_if_exists(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
