# res://scripts/main.gd
# Top-level Game Coordinator for Project Star Squad (GDD v1.1).
# Owns SaveManager, PersistentProfile, RunState, and GeoscapeSim, and routes seamlessly between
# NewRunScreen, GeoscapeScreen, the 6 dedicated Management Screens, MissionScreen, and FinaleScreen.
extends Control

@export var save_dir: String = "user://saves"

var _save_manager: SaveManager
var _tutorial_manager: TutorialManager
var _profile: Dictionary = {}
var _run_state: RunState
var _sim: GeoscapeSim
var _syncing_locale: bool = false
var _saved_geo_speed: GeoscapeSim.Speed = GeoscapeSim.Speed.PAUSED
var _paused_geo_for_tutorial: bool = false
var _saved_geo_speed_options: GeoscapeSim.Speed = GeoscapeSim.Speed.PAUSED
var _paused_geo_for_options: bool = false

@onready var _new_run_screen: NewRunScreen = $NewRunScreen
@onready var _geoscape_screen: GeoscapeScreen = $GeoscapeScreen
@onready var _mission_screen: MissionScreen = $MissionScreen
@onready var _soldiers_screen: SoldiersScreen = $SoldiersScreen
@onready var _interceptors_screen: InterceptorsScreen = $InterceptorsScreen
@onready var _manufacturing_screen: ManufacturingScreen = $ManufacturingScreen
@onready var _research_screen: ResearchScreen = $ResearchScreen
@onready var _buildings_screen: BaseBuildingScreen = $BaseBuildingScreen
@onready var _encyclopedia_screen: EncyclopediaScreen = $EncyclopediaScreen
@onready var _finale_screen: FinaleScreen = $FinaleScreen
@onready var _options_modal: OptionsModal = $OptionsModal
@onready var _tutorial_overlay: TutorialOverlay = $TutorialOverlay


func _ready() -> void:
	if not GameData.is_loaded:
		GameData.load_all_data()
	if not Loc.is_loaded:
		Loc.load_all_catalogs()

	_save_manager = SaveManager.new(save_dir)
	_profile = _save_manager.load_or_create_profile()

	_syncing_locale = true
	var pref_loc: String = str(_profile.get("preferred_locale", "default"))
	Loc.set_locale(pref_loc)
	_syncing_locale = false

	if _profile.has("settings") and typeof(_profile["settings"]) == TYPE_DICTIONARY:
		AudioManager.apply_settings(_profile["settings"] as Dictionary)

	_tutorial_manager = TutorialManager.new()
	if _profile.has("tutorial") and typeof(_profile["tutorial"]) == TYPE_DICTIONARY:
		_tutorial_manager.load_from_dict(_profile["tutorial"] as Dictionary)
	_tutorial_manager.state_changed.connect(_on_tutorial_state_changed)

	if not Loc.locale_changed.is_connected(_on_locale_changed):
		Loc.locale_changed.connect(_on_locale_changed)
	if not AudioManager.settings_changed.is_connected(_on_audio_settings_changed):
		AudioManager.settings_changed.connect(_on_audio_settings_changed)

	_new_run_screen.continue_run_requested.connect(_on_continue_run_requested)
	_new_run_screen.start_new_run_requested.connect(_on_start_new_run_requested)
	_new_run_screen.reset_profile_requested.connect(_on_reset_profile_requested)
	_new_run_screen.options_requested.connect(_open_options_modal)
	_new_run_screen.save_slot_selected.connect(_on_save_slot_selected)
	_new_run_screen.quit_game_requested.connect(_on_quit_game_requested)

	_geoscape_screen.launch_tactical_mission_requested.connect(_on_launch_tactical_mission)
	_geoscape_screen.open_management_screen_requested.connect(_navigate_management_screen)
	_geoscape_screen.veteran_new_run_requested.connect(_on_veteran_new_run_requested)
	_geoscape_screen.autosave_requested.connect(_autosave_current_state)
	_geoscape_screen.run_ended_triggered.connect(_on_run_ended)
	_geoscape_screen.help_requested.connect(func() -> void: _open_group_help("geoscape"))
	_geoscape_screen.options_requested.connect(_open_options_modal)
	_geoscape_screen.tutorial_trigger_requested.connect(func(step_id: String) -> void: _try_show_trigger_tip(step_id, "geoscape"))

	_soldiers_screen.navigate_requested.connect(_navigate_management_screen)
	_soldiers_screen.help_requested.connect(func() -> void: _open_group_help("soldiers"))
	_soldiers_screen.options_requested.connect(_open_options_modal)

	_interceptors_screen.navigate_requested.connect(_navigate_management_screen)
	_interceptors_screen.help_requested.connect(func() -> void: _open_group_help("interceptors"))
	_interceptors_screen.options_requested.connect(_open_options_modal)

	_manufacturing_screen.navigate_requested.connect(_navigate_management_screen)
	_manufacturing_screen.help_requested.connect(func() -> void: _open_group_help("manufacturing"))
	_manufacturing_screen.options_requested.connect(_open_options_modal)

	_research_screen.navigate_requested.connect(_navigate_management_screen)
	_research_screen.help_requested.connect(func() -> void: _open_group_help("research"))
	_research_screen.options_requested.connect(_open_options_modal)

	_buildings_screen.navigate_requested.connect(_navigate_management_screen)
	_buildings_screen.build_new_base_requested.connect(_on_build_new_base_from_buildings)
	_buildings_screen.help_requested.connect(func() -> void: _open_group_help("base_building"))
	_buildings_screen.options_requested.connect(_open_options_modal)

	_encyclopedia_screen.navigate_requested.connect(_navigate_management_screen)
	_encyclopedia_screen.help_requested.connect(func() -> void: _open_group_help("base_building"))
	_encyclopedia_screen.options_requested.connect(_open_options_modal)

	_mission_screen.mission_completed.connect(_on_mission_completed)
	_mission_screen.help_requested.connect(func() -> void: _open_group_help("mission"))
	_mission_screen.options_requested.connect(_open_options_modal)
	_mission_screen.tutorial_trigger_requested.connect(func(step_id: String) -> void: _try_show_trigger_tip(step_id, "mission"))

	_options_modal.closed.connect(_on_options_modal_closed)
	_options_modal.save_and_title_requested.connect(_on_options_save_and_title)
	_options_modal.save_imported.connect(_on_save_imported)
	_options_modal.quit_game_requested.connect(_on_quit_game_requested)

	_tutorial_overlay.overlay_closed.connect(_on_tutorial_overlay_closed)

	_finale_screen.new_run_with_veterans_requested.connect(_show_new_run_screen)
	_finale_screen.main_menu_requested.connect(_show_new_run_screen)

	_show_new_run_screen()


func _exit_tree() -> void:
	if Loc != null and Loc.locale_changed.is_connected(_on_locale_changed):
		Loc.locale_changed.disconnect(_on_locale_changed)
	if AudioManager != null and AudioManager.settings_changed.is_connected(_on_audio_settings_changed):
		AudioManager.settings_changed.disconnect(_on_audio_settings_changed)


func _on_audio_settings_changed(settings: Dictionary) -> void:
	if _save_manager == null:
		return
	_profile["settings"] = settings.duplicate(true)
	_save_manager.save_profile(_profile)


func _on_locale_changed(locale_code: String) -> void:
	if _syncing_locale or _save_manager == null:
		return
	_profile["preferred_locale"] = locale_code
	_save_manager.save_profile(_profile)


func _show_new_run_screen() -> void:
	_geoscape_screen.set_speed(GeoscapeSim.Speed.PAUSED)
	_hide_all_screens()
	_new_run_screen.visible = true
	_new_run_screen.setup_screen(
		_profile,
		_save_manager.get_active_run_preview(),
		_save_manager.get_all_slot_previews(),
		_save_manager.get_active_slot()
	)
	if _tutorial_manager != null:
		_new_run_screen.setup_tutorial_controls(_tutorial_manager.is_enabled())
	AudioManager.play_music("menu_theme")


func _on_save_slot_selected(slot: int) -> void:
	_save_manager.set_active_slot(slot)
	_show_new_run_screen()


func _on_continue_run_requested() -> void:
	var res: Dictionary = _save_manager.load_active_run()
	if not bool(res.get("ok", false)):
		_show_new_run_screen()
		return
	_run_state = RunState.from_save_dict(res["data"] as Dictionary, _profile, GameData)
	_sim = GeoscapeSim.new(_run_state, GameData)
	_show_geoscape(false)


func _on_start_new_run_requested(difficulty_tier: String) -> void:
	_profile["runs_started"] = int(_profile.get("runs_started", 0)) + 1
	_run_state = RunState.create_new_run(_profile, difficulty_tier, GameData)
	_sim = GeoscapeSim.new(_run_state, GameData)
	_show_geoscape(true)
	_autosave_current_state()


func _on_reset_profile_requested() -> void:
	_save_manager.reset_profile()
	_profile = SaveManager.create_default_profile()
	_profile["preferred_locale"] = Loc.get_locale()
	_run_state = null
	_sim = null
	_show_new_run_screen()


func _show_geoscape(spawn_starter_ufo: bool) -> void:
	_hide_all_screens()
	_geoscape_screen.visible = true
	_geoscape_screen.setup_geoscape(_run_state, _sim)

	if spawn_starter_ufo:
		# Spawn 1 starter detected harvest UFO inside HQ radar so the player immediately sees action
		var ufo: Dictionary = _sim.spawn_ufo("harvest", 1, Vector2(0.39, 0.31), Vector2(0.54, 0.28))
		_sim.refresh_radar_detections()
		_geoscape_screen.push_log_event({
			"type": "ufo_detected",
			"ufo_id": str(ufo["id"]),
			"goal": str(ufo["goal"]),
			"continent_id": str(ufo["continent_id"]),
		})
	_geoscape_screen.set_speed(GeoscapeSim.Speed.NORMAL)
	_geoscape_screen.refresh_all()
	AudioManager.play_music("geoscape_theme")
	_try_show_entry_tips("geoscape")


func _on_build_new_base_from_buildings() -> void:
	_on_return_from_base_manager()
	_geoscape_screen.enter_base_placement_mode()


func _navigate_management_screen(screen_id: String, base_id: String = "base_hq") -> void:
	if _run_state == null or _sim == null:
		return
	if _is_any_management_screen_visible() and screen_id != "globe":
		_autosave_current_state()
	var target_base: String = base_id if not base_id.is_empty() else "base_hq"
	match screen_id:
		"globe":
			_on_return_from_base_manager()
		"soldiers":
			_geoscape_screen.set_speed(GeoscapeSim.Speed.PAUSED)
			_hide_all_screens()
			_soldiers_screen.visible = true
			_soldiers_screen.setup_screen(_run_state, _sim.base_ops, _sim.roster_manager, target_base)
			_try_show_entry_tips("soldiers")
		"interceptors":
			_geoscape_screen.set_speed(GeoscapeSim.Speed.PAUSED)
			_hide_all_screens()
			_interceptors_screen.visible = true
			_interceptors_screen.setup_screen(_run_state, _sim.base_ops, _sim.roster_manager, target_base)
			_try_show_entry_tips("interceptors")
		"manufacturing":
			_geoscape_screen.set_speed(GeoscapeSim.Speed.PAUSED)
			_hide_all_screens()
			_manufacturing_screen.visible = true
			_manufacturing_screen.setup_screen(_run_state, _sim.base_ops, _sim.roster_manager, target_base)
			_try_show_entry_tips("manufacturing")
		"research":
			_geoscape_screen.set_speed(GeoscapeSim.Speed.PAUSED)
			_hide_all_screens()
			_research_screen.visible = true
			_research_screen.setup_screen(_run_state, _sim.base_ops, _sim.roster_manager, target_base)
			_try_show_entry_tips("research")
		"buildings":
			_geoscape_screen.set_speed(GeoscapeSim.Speed.PAUSED)
			_hide_all_screens()
			_buildings_screen.visible = true
			_buildings_screen.setup_screen(_run_state, _sim.base_ops, _sim.roster_manager, target_base)
			_try_show_entry_tips("base_building")
		"encyclopedia":
			_geoscape_screen.set_speed(GeoscapeSim.Speed.PAUSED)
			_hide_all_screens()
			_encyclopedia_screen.visible = true
			_encyclopedia_screen.setup_screen(_run_state, _sim.base_ops, _sim.roster_manager, target_base)
		_:
			pass


func _hide_all_screens() -> void:
	_new_run_screen.visible = false
	_geoscape_screen.visible = false
	_mission_screen.visible = false
	_soldiers_screen.visible = false
	_interceptors_screen.visible = false
	_manufacturing_screen.visible = false
	_research_screen.visible = false
	_buildings_screen.visible = false
	_encyclopedia_screen.visible = false
	_finale_screen.visible = false


func _is_any_management_screen_visible() -> bool:
	return (
		_soldiers_screen.visible
		or _interceptors_screen.visible
		or _manufacturing_screen.visible
		or _research_screen.visible
		or _buildings_screen.visible
		or _encyclopedia_screen.visible
	)


func _active_management_screen() -> Control:
	if _soldiers_screen.visible:
		return _soldiers_screen
	if _interceptors_screen.visible:
		return _interceptors_screen
	if _manufacturing_screen.visible:
		return _manufacturing_screen
	if _research_screen.visible:
		return _research_screen
	if _buildings_screen.visible:
		return _buildings_screen
	if _encyclopedia_screen.visible:
		return _encyclopedia_screen
	return null


func _on_return_from_base_manager() -> void:
	_autosave_current_state()
	_hide_all_screens()
	_geoscape_screen.visible = true
	_geoscape_screen.refresh_all()


func _on_save_and_menu_requested() -> void:
	_autosave_current_state()
	_show_new_run_screen()


func _on_launch_tactical_mission(site_id: String, squad_ids: Array[String]) -> void:
	var site: Dictionary = _run_state.get_mission_site(site_id)
	if site.is_empty():
		return
	var squad: Array[Dictionary] = _run_state.prepare_mission_squad(squad_ids, GameData)
	if squad.is_empty():
		return
	var refill_warnings: Array[Dictionary] = _sim.roster_manager.refill_squad_consumables(_run_state, squad)
	for warn: Dictionary in refill_warnings:
		_geoscape_screen.push_log_event(warn)
	_geoscape_screen.set_speed(GeoscapeSim.Speed.PAUSED)
	_hide_all_screens()
	_mission_screen.visible = true
	_mission_screen.start_mission(_run_state, site, squad)
	AudioManager.play_music("mission_theme")
	_try_show_entry_tips("mission")


func _on_mission_completed(summary: Dictionary, mission_site_id: String) -> void:
	var events: Array[Dictionary] = _sim.apply_mission_summary(summary, mission_site_id)
	var end_event: Dictionary = {}
	for ev: Dictionary in events:
		if str(ev.get("type", "")) == "run_ended":
			end_event = ev
			break

	if not end_event.is_empty():
		_on_run_ended(end_event)
		return

	_autosave_current_state()
	_hide_all_screens()
	_geoscape_screen.visible = true
	_geoscape_screen.set_speed(GeoscapeSim.Speed.PAUSED)
	for ev: Dictionary in events:
		_geoscape_screen.push_log_event(ev)
	_geoscape_screen.refresh_all()
	AudioManager.play_music("geoscape_theme")


func _on_run_ended(event: Dictionary) -> void:
	var outcome_res: Dictionary = _save_manager.record_run_outcome(_profile, event, _run_state)
	_profile = outcome_res["profile"] as Dictionary
	_geoscape_screen.set_speed(GeoscapeSim.Speed.PAUSED)
	_hide_all_screens()
	_finale_screen.visible = true
	_finale_screen.setup_finale(event, _run_state, _profile, {
		"is_new_ending": bool(outcome_res.get("is_new_ending", false)),
		"is_new_difficulty": bool(outcome_res.get("is_new_difficulty", false)),
	})
	AudioManager.play_music("menu_theme")


func _on_veteran_new_run_requested() -> void:
	if _run_state != null:
		_profile = _save_manager.sync_roster_to_profile(_profile, _run_state)
		_save_manager.save_profile(_profile)
	_save_manager.delete_active_run()
	_show_new_run_screen()


func _autosave_current_state() -> void:
	if _run_state == null or _save_manager == null:
		return
	if _run_state.run_status != "active":
		return
	_profile = _save_manager.sync_roster_to_profile(_profile, _run_state)
	_save_manager.save_profile(_profile)
	_save_manager.save_active_run(_run_state)


func _on_tutorial_state_changed(tut_state: Dictionary) -> void:
	if _save_manager == null:
		return
	_profile["tutorial"] = tut_state.duplicate(true)
	_save_manager.save_profile(_profile)
	if _new_run_screen != null:
		_new_run_screen.setup_tutorial_controls(bool(tut_state.get("enabled", true)))


func _on_tutorial_toggled(enabled: bool) -> void:
	if _tutorial_manager != null:
		_tutorial_manager.set_enabled(enabled)


func _on_tutorial_reset_requested() -> void:
	if _tutorial_manager != null:
		_tutorial_manager.reset_tutorials()


func _open_group_help(group_id: String) -> void:
	if _tutorial_manager == null:
		return
	var steps: Array[Dictionary] = _tutorial_manager.get_all_steps_for_group(group_id)
	_show_tutorial_steps(steps, group_id)


func _try_show_entry_tips(group_id: String) -> void:
	if _tutorial_manager == null or _tutorial_overlay.visible:
		return
	var steps: Array[Dictionary] = _tutorial_manager.get_entry_steps_for_group(group_id)
	if not steps.is_empty():
		_show_tutorial_steps(steps, group_id)


func _try_show_trigger_tip(step_id: String, group_id: String) -> void:
	if _tutorial_manager == null or _tutorial_overlay.visible:
		return
	var step: Dictionary = _tutorial_manager.get_trigger_step(step_id)
	if not step.is_empty():
		_show_tutorial_steps([step], group_id)


func _show_tutorial_steps(steps: Array, group_id: String) -> void:
	if steps.is_empty():
		return
	if group_id == "geoscape" and _geoscape_screen.visible and not _paused_geo_for_tutorial:
		_saved_geo_speed = _geoscape_screen.get_speed()
		_paused_geo_for_tutorial = true
		_geoscape_screen.set_speed(GeoscapeSim.Speed.PAUSED)

	var resolver := func(target_id: String) -> Control:
		if group_id == "geoscape":
			return _geoscape_screen.get_tutorial_spotlight(target_id)
		elif group_id == "mission":
			return _mission_screen.get_tutorial_spotlight(target_id)
		elif group_id in ["soldiers", "interceptors", "research", "manufacturing", "base_building", "base"]:
			var active_mgmt: Control = _active_management_screen()
			if active_mgmt != null and active_mgmt.has_method("get_tutorial_spotlight"):
				return active_mgmt.call("get_tutorial_spotlight", target_id) as Control
		return null
	_tutorial_overlay.show_steps(steps, _tutorial_manager, resolver)


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var ek: InputEventKey = event as InputEventKey
	if not ek.pressed or ek.echo or ek.keycode != KEY_ESCAPE:
		return
	if _tutorial_overlay.visible or _options_modal.visible or _finale_screen.visible:
		return
	if _geoscape_screen.visible and _geoscape_screen.has_method("has_open_modal") and bool(_geoscape_screen.call("has_open_modal")):
		return
	if _mission_screen.visible and _mission_screen.has_method("has_open_modal") and bool(_mission_screen.call("has_open_modal")):
		return
	if _manufacturing_screen.visible and _manufacturing_screen.has_open_modal():
		return
	if _research_screen.visible and _research_screen.has_open_modal():
		return
	if _is_any_management_screen_visible():
		_on_return_from_base_manager()
		get_viewport().set_input_as_handled()
		return
	_open_options_modal()
	get_viewport().set_input_as_handled()


func _open_options_modal() -> void:
	if _options_modal.visible:
		return
	var show_save_title: bool = (_geoscape_screen.visible and _run_state != null and _run_state.run_status == "active")
	if _geoscape_screen.visible and not _paused_geo_for_options:
		_saved_geo_speed_options = _geoscape_screen.get_speed()
		_paused_geo_for_options = true
		_geoscape_screen.set_speed(GeoscapeSim.Speed.PAUSED)
	_options_modal.open_options(_tutorial_manager, show_save_title, _save_manager)


func _on_options_modal_closed() -> void:
	if _paused_geo_for_options:
		_paused_geo_for_options = false
		if _geoscape_screen.visible and _run_state != null and _run_state.run_status == "active":
			_geoscape_screen.set_speed(_saved_geo_speed_options)


func _on_options_save_and_title() -> void:
	_paused_geo_for_options = false
	_on_save_and_menu_requested()


func _on_save_imported() -> void:
	_paused_geo_for_options = false
	_profile = _save_manager.load_or_create_profile()
	_syncing_locale = true
	Loc.set_locale(str(_profile.get("preferred_locale", "default")))
	_syncing_locale = false
	if _profile.has("settings") and typeof(_profile["settings"]) == TYPE_DICTIONARY:
		AudioManager.apply_settings(_profile["settings"] as Dictionary)
	if _tutorial_manager != null and _profile.has("tutorial") and typeof(_profile["tutorial"]) == TYPE_DICTIONARY:
		_tutorial_manager.load_from_dict(_profile["tutorial"] as Dictionary)
	_run_state = null
	_sim = null
	_options_modal.close_options()
	_show_new_run_screen()


func _on_quit_game_requested() -> void:
	_autosave_current_state()
	if not OS.has_feature("web"):
		get_tree().quit()


func _on_tutorial_overlay_closed() -> void:
	if _paused_geo_for_tutorial:
		_paused_geo_for_tutorial = false
		if _geoscape_screen.visible and _run_state != null and _run_state.run_status == "active":
			_geoscape_screen.set_speed(_saved_geo_speed)
