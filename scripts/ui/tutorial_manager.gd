# res://scripts/ui/tutorial_manager.gd
# Pure controller managing Project Star Squad's 11 kid-friendly contextual tutorial tips
# across Geoscape, Mission Hex Grid, and the dedicated management screens (persisted in profile.json).
class_name TutorialManager
extends RefCounted

signal state_changed(tutorial_state: Dictionary)

const STEP_CATALOG: Array[Dictionary] = [
	# --- Geoscape Chain (Pilot Vega, f) ---
	{
		"id": "geo_radar_clock",
		"group": "geoscape",
		"speaker_id": "pilot_vega",
		"speaker_gender": "f",
		"speaker_role_key": "tutorial.speaker.vega",
		"title_key": "tutorial.geo_radar_clock.title",
		"body_key": "tutorial.geo_radar_clock.body",
		"spotlight_target_id": "command_dock",
		"auto_on_entry": true,
	},
	{
		"id": "geo_interception",
		"group": "geoscape",
		"speaker_id": "pilot_vega",
		"speaker_gender": "f",
		"speaker_role_key": "tutorial.speaker.vega",
		"title_key": "tutorial.geo_interception.title",
		"body_key": "tutorial.geo_interception.body",
		"spotlight_target_id": "earth_map",
		"auto_on_entry": false,
	},
	{
		"id": "geo_deploy_squad",
		"group": "geoscape",
		"speaker_id": "pilot_vega",
		"speaker_gender": "f",
		"speaker_role_key": "tutorial.speaker.vega",
		"title_key": "tutorial.geo_deploy_squad.title",
		"body_key": "tutorial.geo_deploy_squad.body",
		"spotlight_target_id": "inspector",
		"auto_on_entry": false,
	},
	# --- Mission Hex Chain (Nova f, Rex m) ---
	{
		"id": "mission_hex_explore",
		"group": "mission",
		"speaker_id": "sniper_nova",
		"speaker_gender": "f",
		"speaker_role_key": "tutorial.speaker.nova",
		"title_key": "tutorial.mission_hex_explore.title",
		"body_key": "tutorial.mission_hex_explore.body",
		"spotlight_target_id": "hex_board",
		"auto_on_entry": true,
	},
	{
		"id": "mission_skills_odds",
		"group": "mission",
		"speaker_id": "assault_rex",
		"speaker_gender": "m",
		"speaker_role_key": "tutorial.speaker.rex",
		"title_key": "tutorial.mission_skills_odds.title",
		"body_key": "tutorial.mission_skills_odds.body",
		"spotlight_target_id": "skills_panel",
		"auto_on_entry": true,
	},
	{
		"id": "mission_retry_retreat",
		"group": "mission",
		"speaker_id": "sniper_nova",
		"speaker_gender": "f",
		"speaker_role_key": "tutorial.speaker.nova",
		"title_key": "tutorial.mission_retry_retreat.title",
		"body_key": "tutorial.mission_retry_retreat.body",
		"spotlight_target_id": "top_bar",
		"auto_on_entry": false,
	},
	# --- Dedicated Management Screens ---
	{
		"id": "base_roster_medbay",
		"group": "soldiers",
		"speaker_id": "assault_rex",
		"speaker_gender": "m",
		"speaker_role_key": "tutorial.speaker.rex",
		"title_key": "tutorial.base_roster_medbay.title",
		"body_key": "tutorial.base_roster_medbay.body",
		"spotlight_target_id": "dossier_panel",
		"auto_on_entry": true,
	},
	{
		"id": "interceptors_hangar",
		"group": "interceptors",
		"speaker_id": "pilot_vega",
		"speaker_gender": "f",
		"speaker_role_key": "tutorial.speaker.vega",
		"title_key": "tutorial.interceptors_hangar.title",
		"body_key": "tutorial.interceptors_hangar.body",
		"spotlight_target_id": "hangar_panel",
		"auto_on_entry": true,
	},
	{
		"id": "base_research_lab",
		"group": "research",
		"speaker_id": "tech_pip",
		"speaker_gender": "m",
		"speaker_role_key": "tutorial.speaker.pip",
		"title_key": "tutorial.base_research_lab.title",
		"body_key": "tutorial.base_research_lab.body",
		"spotlight_target_id": "research_panel",
		"auto_on_entry": true,
	},
	{
		"id": "base_workshop_storage",
		"group": "manufacturing",
		"speaker_id": "tech_pip",
		"speaker_gender": "m",
		"speaker_role_key": "tutorial.speaker.pip",
		"title_key": "tutorial.base_workshop_storage.title",
		"body_key": "tutorial.base_workshop_storage.body",
		"spotlight_target_id": "manufacturing_panel",
		"auto_on_entry": true,
	},
	{
		"id": "base_buildings_opedia",
		"group": "base_building",
		"speaker_id": "tech_pip",
		"speaker_gender": "m",
		"speaker_role_key": "tutorial.speaker.pip",
		"title_key": "tutorial.base_buildings_opedia.title",
		"body_key": "tutorial.base_buildings_opedia.body",
		"spotlight_target_id": "buildings_panel",
		"auto_on_entry": true,
	},
]

var _enabled: bool = true
var _seen_steps: Array[String] = []


func to_save_dict() -> Dictionary:
	return {
		"enabled": _enabled,
		"seen_steps": _seen_steps.duplicate(),
	}


func load_from_dict(data: Dictionary) -> void:
	_enabled = bool(data.get("enabled", true))
	_seen_steps.clear()
	for raw_id: Variant in data.get("seen_steps", []):
		var sid: String = str(raw_id)
		if not sid.is_empty() and not _seen_steps.has(sid):
			_seen_steps.append(sid)


func is_enabled() -> bool:
	return _enabled


func set_enabled(enabled: bool) -> void:
	if _enabled == enabled:
		return
	_enabled = enabled
	state_changed.emit(to_save_dict())


func is_step_seen(step_id: String) -> bool:
	return _seen_steps.has(step_id)


func get_all_steps_for_group(group_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for step: Dictionary in STEP_CATALOG:
		if str(step.get("group", "")) == group_id:
			out.append(step.duplicate(true))
	return out


func get_pending_steps_for_group(group_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not _enabled:
		return out
	for step: Dictionary in STEP_CATALOG:
		if str(step.get("group", "")) == group_id and not _seen_steps.has(str(step.get("id", ""))):
			out.append(step.duplicate(true))
	return out


func get_entry_steps_for_group(group_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not _enabled:
		return out
	for step: Dictionary in STEP_CATALOG:
		if str(step.get("group", "")) == group_id and bool(step.get("auto_on_entry", false)):
			if not _seen_steps.has(str(step.get("id", ""))):
				out.append(step.duplicate(true))
	return out


func get_trigger_step(step_id: String) -> Dictionary:
	if not _enabled or _seen_steps.has(step_id):
		return {}
	for step: Dictionary in STEP_CATALOG:
		if str(step.get("id", "")) == step_id:
			return step.duplicate(true)
	return {}


func mark_step_seen(step_id: String) -> void:
	if step_id.is_empty() or _seen_steps.has(step_id):
		return
	_seen_steps.append(step_id)
	state_changed.emit(to_save_dict())


func mark_group_seen(group_id: String) -> void:
	var changed: bool = false
	for step: Dictionary in STEP_CATALOG:
		if str(step.get("group", "")) == group_id:
			var sid: String = str(step.get("id", ""))
			if not _seen_steps.has(sid):
				_seen_steps.append(sid)
				changed = true
	if changed:
		state_changed.emit(to_save_dict())


func skip_all_tutorials() -> void:
	_enabled = false
	for step: Dictionary in STEP_CATALOG:
		var sid: String = str(step.get("id", ""))
		if not _seen_steps.has(sid):
			_seen_steps.append(sid)
	state_changed.emit(to_save_dict())


func reset_tutorials() -> void:
	_enabled = true
	_seen_steps.clear()
	state_changed.emit(to_save_dict())
