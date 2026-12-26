# res://scripts/mission/mission_screen.gd
# Redesigned FullHD Tactical Mission Screen (UX Phase 1, GDD v1.2).
# Layout: Left ~62% HexBoard | Right ~38% Challenge Card above all 3 soldiers with inline skill buttons.
# Clicking any soldier's inline skill directly resolves that attempt on the selected hex.
class_name MissionScreen
extends Control

signal mission_completed(summary: Dictionary, mission_site_id: String)
signal help_requested
signal options_requested
signal tutorial_trigger_requested(step_id: String)

enum MissionState {
	ACTIVE,
	VICTORY,
	RETREATED,
	SQUAD_KO,
}

const ROLE_COLORS: Dictionary = {
	"assault": Color(0.902, 0.224, 0.275),
	"sniper": Color(0.227, 0.525, 1.000),
	"tech": Color(0.000, 0.831, 1.000),
	"envoy": Color(0.608, 0.365, 0.898),
}

const BAND_COLORS: Dictionary = {
	"green": Color(0.18, 0.62, 0.36),
	"yellow": Color(0.78, 0.58, 0.14),
	"red": Color(0.76, 0.22, 0.26),
}

const COLOR_CARD_BG := Color(0.102, 0.184, 0.294)
const COLOR_CARD_SELECTED := Color(0.145, 0.255, 0.400)
const COLOR_ACCENT_CYAN := Color(0.000, 0.831, 1.000)
const COLOR_ACCENT_GOLD := Color(1.000, 0.820, 0.400)

var _resolver: ChallengeResolver
var _grid_generator: MissionGridGenerator
var _mission_summary: MissionSummary

var _run_state: RunState
var _mission_site_id: String = ""
var _mission_type: String = "landed_ufo"
var _difficulty_tier: String = "cadet"
var _max_challenge_tier: int = 2
var _last_summary: Dictionary = {}
var _campaign_mode: bool = false

var _mission_state: MissionState = MissionState.ACTIVE
var _mission_state_data: Dictionary = {}
var _mission_grid: Dictionary = {}
var _squad: Array[Dictionary] = []
var _soldier_skill_buttons: Array[Array] = [] # Array of Array[Button] indexed by soldier index
var _selected_tile_coords: Vector2i = Vector2i(-1, -1)
var _last_cleared_coords: Vector2i = Vector2i.ZERO
var _objective_coords: Vector2i = Vector2i(4, 2)

var _mission_xp: int = 0
var _mission_credits: int = 0
var _tiles_cleared_count: int = 0
var _obtained_alien_tech_ids: Array[String] = []
var _revealed_meters: Dictionary = {
	"alien_exhaustion": false,
	"diplomatic_trust": false,
}
var _log_entries: Array[Dictionary] = []
var _ui_initialized: bool = false

var _mission_title_label: Label
var _radar_label: Label
var _xp_label: Label
var _credits_icon: TextureRect
var _credits_label: Label
var _progress_label: Label
var _help_button: Button
var _options_button: Button
var _retreat_button: Button
var _new_mission_button: Button
var _grid_header: Label
var _hex_board: HexBoard
var _legend_label: Label
var _challenge_situation_btn: Button
var _challenge_portrait: TextureRect
var _challenge_expand_badge: PanelContainer
var _challenge_expand_label: Label
var _challenge_title: Label
var _challenge_badge: Label
var _challenge_desc: Label
var _challenge_penalty: Label
var _squad_skills_header: Label
var _squad_skills_container: VBoxContainer
var _log_header: Label
var _action_log: RichTextLabel
var _popup_layer: FloatingPopupLayer
var _screen_shaker: ScreenShaker
var _comic_modal: ChallengeComicModal
var _pending_end_state: int = -1
var _pending_retry_tip: bool = false
var _post_mission_screen: PostMissionScreen


func _ready() -> void:
	_ensure_ui_initialized()


func _ensure_ui_initialized() -> void:
	if _ui_initialized:
		return
	var top_hbox: HBoxContainer = $MarginContainer/RootVBox/TopBar/TopBarMargin/TopBarHBox
	_mission_title_label = top_hbox.get_node("MissionTitle") as Label
	_radar_label = top_hbox.get_node("RadarLabel") as Label
	_xp_label = top_hbox.get_node("TallyHBox/XpLabel") as Label
	_credits_icon = top_hbox.get_node("TallyHBox/CreditsHBox/CreditsIcon") as TextureRect
	_credits_label = top_hbox.get_node("TallyHBox/CreditsHBox/CreditsLabel") as Label
	_progress_label = top_hbox.get_node("TallyHBox/ProgressLabel") as Label
	_help_button = top_hbox.get_node("HelpButton") as Button
	_options_button = top_hbox.get_node("OptionsButton") as Button
	_retreat_button = top_hbox.get_node("RetreatButton") as Button
	_new_mission_button = top_hbox.get_node("NewMissionButton") as Button

	var board_vbox: VBoxContainer = $MarginContainer/RootVBox/ContentHBox/BoardPanel/BoardMargin/BoardVBox
	_grid_header = board_vbox.get_node("GridHeader") as Label
	_hex_board = board_vbox.get_node("HexBoard") as HexBoard
	_hex_board.tile_selected.connect(_on_tile_selected)
	_legend_label = board_vbox.get_node("LegendLabel") as Label

	var right_vbox: VBoxContainer = $MarginContainer/RootVBox/ContentHBox/RightPanel/RightMargin/RightVBox
	var ch_outer: VBoxContainer = right_vbox.get_node("ChallengeCard/ChallengeMargin/ChallengeOuterVBox") as VBoxContainer
	_challenge_situation_btn = ch_outer.get_node("ChallengeTopHBox/ChallengeSituationButton") as Button
	_challenge_portrait = _challenge_situation_btn.get_node("ChallengePortrait") as TextureRect
	_challenge_expand_badge = _challenge_situation_btn.get_node("ExpandBadge") as PanelContainer
	_challenge_expand_label = _challenge_expand_badge.get_node("ExpandLabel") as Label
	_challenge_title = ch_outer.get_node("ChallengeTopHBox/ChallengeInfoVBox/ChallengeHeaderHBox/ChallengeTitle") as Label
	_challenge_badge = ch_outer.get_node("ChallengeTopHBox/ChallengeInfoVBox/ChallengeHeaderHBox/ChallengeBadge") as Label
	_challenge_desc = ch_outer.get_node("ChallengeTopHBox/ChallengeInfoVBox/ChallengeDesc") as Label
	_challenge_penalty = ch_outer.get_node("ChallengePenalty") as Label
	_squad_skills_header = right_vbox.get_node("SquadSkillsHeader") as Label
	_squad_skills_container = right_vbox.get_node("SquadSkillsScroll/SquadSkillsContainer") as VBoxContainer

	_log_header = $MarginContainer/RootVBox/LogPanel/LogMargin/LogVBox/LogHeader
	_action_log = $MarginContainer/RootVBox/LogPanel/LogMargin/LogVBox/ActionLog
	_popup_layer = $FloatingPopupLayer
	_screen_shaker = $ScreenShaker
	_screen_shaker.set_target($MarginContainer, null, false)
	_comic_modal = $ChallengeComicModal
	_post_mission_screen = $PostMissionScreen

	var gd: Node = _get_game_data()
	if gd != null and not bool(gd.get("is_loaded")):
		gd.call("load_all_data")
	var loc: Node = _get_loc()
	if loc != null and not bool(loc.get("is_loaded")):
		loc.call("load_all_catalogs")

	_resolver = ChallengeResolver.new(gd)
	_grid_generator = MissionGridGenerator.new(gd)

	_retreat_button.pressed.connect(_on_retreat_pressed)
	_new_mission_button.pressed.connect(_on_new_mission_pressed)
	_post_mission_screen.new_mission_requested.connect(_on_debrief_continue)
	_post_mission_screen.continue_requested.connect(_on_debrief_continue)
	_comic_modal.comic_dismissed.connect(_on_comic_dismissed)
	_comic_modal.skip_comics_toggled.connect(func(skip: bool) -> void:
		var am: Node = _get_audio_manager()
		if am != null and am.has_method("set_show_challenge_comics"):
			am.call("set_show_challenge_comics", not skip)
	)
	_help_button.pressed.connect(func() -> void:
		_play_sfx("ui_click")
		help_requested.emit()
	)
	_options_button.pressed.connect(func() -> void:
		_play_sfx("ui_click")
		options_requested.emit()
	)

	if loc != null and loc.has_signal("locale_changed") and not loc.is_connected("locale_changed", _on_locale_changed):
		loc.connect("locale_changed", _on_locale_changed)

	var tm: Node = _get_tooltip_manager()
	if tm != null and tm.has_method("bind_control"):
		tm.call("bind_control", _radar_label, _build_radar_tooltip)
		tm.call("bind_control", _challenge_situation_btn, _build_situation_button_tooltip)

	_challenge_situation_btn.pressed.connect(_on_situation_button_pressed)
	_style_static_chrome()
	_ui_initialized = true


func _exit_tree() -> void:
	var loc: Node = _get_loc()
	if loc != null and loc.has_signal("locale_changed") and loc.is_connected("locale_changed", _on_locale_changed):
		loc.disconnect("locale_changed", _on_locale_changed)


func has_open_modal() -> bool:
	return (_comic_modal != null and _comic_modal.visible) or (_post_mission_screen != null and _post_mission_screen.visible)


func get_hex_board() -> HexBoard:
	_ensure_ui_initialized()
	return _hex_board


func get_situation_expand_button() -> Button:
	_ensure_ui_initialized()
	return _challenge_situation_btn


func get_comic_modal() -> ChallengeComicModal:
	_ensure_ui_initialized()
	return _comic_modal


func open_selected_tile_situation_comic() -> bool:
	_ensure_ui_initialized()
	var tiles: Dictionary = _mission_grid.get("tiles", {})
	if _selected_tile_coords == Vector2i(-1, -1) or not tiles.has(_selected_tile_coords):
		return false
	var td: Dictionary = tiles[_selected_tile_coords] as Dictionary
	var ch: Dictionary = td.get("challenge", {}) as Dictionary
	if ch.is_empty():
		return false
	var sit: Dictionary = ChallengeComicResolver.resolve_situation_comic(ch, td)
	_comic_modal.present_situation(sit)
	return true


func _on_situation_button_pressed() -> void:
	var tm: Node = _get_tooltip_manager()
	if tm != null and tm.has_method("hide_tooltip"):
		tm.call("hide_tooltip")
	if open_selected_tile_situation_comic():
		_play_sfx("ui_click")


func _build_situation_button_tooltip() -> Dictionary:
	var tiles: Dictionary = _mission_grid.get("tiles", {})
	if _selected_tile_coords == Vector2i(-1, -1) or not tiles.has(_selected_tile_coords):
		return {}
	var td: Dictionary = tiles[_selected_tile_coords] as Dictionary
	var ch: Dictionary = td.get("challenge", {}) as Dictionary
	var ch_id: String = str(ch.get("id", ""))
	var tags: Array[String] = []
	for rt: Variant in ch.get("prominent_tags", []):
		tags.append(_t("term.tag." + str(rt), {}, "action_tag"))
	var app_names: Array[String] = []
	for raw_a: Variant in ch.get("approaches", []):
		var a: Dictionary = raw_a as Dictionary
		app_names.append(_data_str("approach", "%s.%s" % [ch_id, str(a.get("id", ""))], "label", str(a.get("label", ""))))
	return {
		"title": _data_str("challenge", ch_id, "name", str(ch.get("name", ""))),
		"summary": _t("mission.situation.tooltip_summary"),
		"details": _t("mission.situation.tooltip_details", {
			"tier": int(ch.get("tier", 1)),
			"damage": int(ch.get("fail_hp_damage", 2)),
			"tags": ", ".join(tags) if not tags.is_empty() else "-",
			"approaches": " / ".join(app_names) if not app_names.is_empty() else "-",
		}),
		"accent_color": COLOR_ACCENT_CYAN,
	}


func get_soldier_skill_buttons(soldier_index: int) -> Array[Button]:
	_ensure_ui_initialized()
	var out: Array[Button] = []
	if soldier_index >= 0 and soldier_index < _soldier_skill_buttons.size():
		for raw_b: Variant in _soldier_skill_buttons[soldier_index]:
			if raw_b is Button:
				out.append(raw_b as Button)
	return out


func start_mission(run_state: RunState, mission_site: Dictionary, squad: Array[Dictionary]) -> void:
	_ensure_ui_initialized()
	_run_state = run_state
	_campaign_mode = (run_state != null)
	_mission_site_id = str(mission_site.get("id", ""))
	_mission_type = str(mission_site.get("mission_type", "landed_ufo"))
	_difficulty_tier = str(mission_site.get("difficulty_tier", run_state.difficulty_tier if run_state != null else "cadet"))
	_max_challenge_tier = int(mission_site.get("max_tier", 2))

	_mission_state = MissionState.ACTIVE
	_mission_state_data = {}
	_mission_xp = 0
	_mission_credits = 0
	_tiles_cleared_count = 0
	_last_summary = {}
	_log_entries.clear()
	_selected_tile_coords = Vector2i(-1, -1)

	_obtained_alien_tech_ids = run_state.obtained_alien_tech_ids.duplicate() if run_state != null else []
	_revealed_meters = run_state.revealed_meters.duplicate(true) if run_state != null else {"alien_exhaustion": false, "diplomatic_trust": false}

	_squad = []
	for s: Dictionary in squad:
		_squad.append(s.duplicate(true))

	var grid_size: int = clampi(int(mission_site.get("grid_size", 5)), 5, 8)
	_mission_grid = _grid_generator.generate_mission_grid(_mission_type, _max_challenge_tier, grid_size, grid_size)
	_last_cleared_coords = _mission_grid.get("start_coords", Vector2i(0, 2)) as Vector2i
	_objective_coords = _mission_grid.get("objective_coords", Vector2i(4, 2)) as Vector2i
	var total_non_start: int = maxi(0, (_mission_grid.get("tiles", {}) as Dictionary).size() - 1)
	_mission_summary = MissionSummary.new(
		_mission_type,
		_difficulty_tier,
		total_non_start,
		_squad,
		_revealed_meters
	)

	_pending_end_state = -1
	_pending_retry_tip = false
	if _comic_modal != null:
		_comic_modal.visible = false
	_new_mission_button.visible = not _campaign_mode
	_post_mission_screen.set_new_mission_button_visible(not _campaign_mode)
	_post_mission_screen.visible = false
	_retreat_button.disabled = false
	_action_log.clear()
	if _popup_layer != null:
		_popup_layer.clear_all()
	var margin_node: MarginContainer = $MarginContainer
	margin_node.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if _screen_shaker != null:
		_screen_shaker.reset()

	_refresh_static_labels()
	_build_tile_grid_ui()
	_update_hud()
	_refresh_challenge_and_squad_ui()

	_push_log({"type": "deployed"})
	if not _obtained_alien_tech_ids.is_empty():
		_push_log({"type": "tech_bank", "count": _obtained_alien_tech_ids.size()})


func get_mission_title_text() -> String:
	return _mission_title_label.text if _mission_title_label != null else ""


func get_tutorial_spotlight(target_id: String) -> Control:
	_ensure_ui_initialized()
	match target_id:
		"hex_board":
			return _hex_board
		"skills_panel":
			return $MarginContainer/RootVBox/ContentHBox/RightPanel
		"top_bar":
			return $MarginContainer/RootVBox/TopBar
		_:
			return null


func _on_locale_changed(_locale_code: String) -> void:
	_refresh_static_labels()
	_update_hud()
	_refresh_challenge_and_squad_ui()
	_rerender_action_log()


func _refresh_static_labels() -> void:
	_mission_title_label.text = _t("hud.mission_title_dynamic", {
		"mission_type": _t("geoscape.site_title." + _mission_type).to_upper(),
	})
	_retreat_button.text = _t("hud.button.retreat")
	_options_button.text = _t("hud.button.options")
	_help_button.tooltip_text = _t("tutorial.button.help_tooltip")
	_new_mission_button.text = _t("hud.button.new_mission")
	_grid_header.text = _t("hud.header.grid")
	_legend_label.text = _t("hud.header.legend")
	_squad_skills_header.text = _t("hud.header.squad_actions")
	_log_header.text = _t("hud.header.log")


func _style_static_chrome() -> void:
	var credits_tex: Texture2D = AssetLibrary.get_resource_icon("credits")
	_credits_icon.texture = credits_tex
	_credits_icon.visible = (credits_tex != null)

	UiButtonStyler.style_button(
		_retreat_button,
		Color(0.76, 0.28, 0.18), Color(1.0, 0.56, 0.36),
		Color(0.86, 0.36, 0.24), COLOR_ACCENT_GOLD,
		Color(0.62, 0.20, 0.12), COLOR_ACCENT_GOLD,
		2, 8, 14.0, 8.0
	)
	UiButtonStyler.style_button(
		_new_mission_button,
		Color(0.12, 0.38, 0.62), COLOR_ACCENT_CYAN,
		Color(0.18, 0.48, 0.74), Color(0.55, 0.94, 1.0),
		Color(0.08, 0.28, 0.48), COLOR_ACCENT_GOLD,
		2, 8, 14.0, 8.0
	)
	UiButtonStyler.style_button(
		_challenge_situation_btn,
		Color(0.08, 0.14, 0.24), Color(0.24, 0.44, 0.64),
		Color(0.10, 0.20, 0.34), COLOR_ACCENT_CYAN,
		Color(0.06, 0.12, 0.22), COLOR_ACCENT_GOLD,
		2, 8, 4.0, 4.0
	)
	_challenge_expand_badge.add_theme_stylebox_override("panel", _make_flat_box(Color(0.04, 0.09, 0.16, 0.92), COLOR_ACCENT_CYAN, 1, 5))


func _on_new_mission_pressed() -> void:
	start_mission(_run_state, {"id": _mission_site_id, "mission_type": _mission_type, "difficulty_tier": _difficulty_tier, "max_tier": _max_challenge_tier}, _squad)


func _on_comic_dismissed() -> void:
	if _pending_end_state >= 0:
		var end_s: MissionState = _pending_end_state as MissionState
		_pending_end_state = -1
		_pending_retry_tip = false
		_trigger_mission_end(end_s)
	elif _pending_retry_tip:
		_pending_retry_tip = false
		tutorial_trigger_requested.emit("mission_retry_retreat")


func _maybe_present_comic(challenge: Dictionary, skill: Dictionary, outcome: Dictionary, soldier: Dictionary) -> bool:
	var am: Node = _get_audio_manager()
	var settings: Dictionary = am.call("get_settings") as Dictionary if (am != null and am.has_method("get_settings")) else {}
	if ChallengeComicResolver.should_skip_comics(settings):
		return false
	if _comic_modal == null:
		return false
	var desc: Dictionary = ChallengeComicResolver.resolve_panel(challenge, skill, outcome, soldier)
	var skip_checked: bool = not bool(settings.get("show_challenge_comics", true))
	_comic_modal.present(desc, soldier, challenge, outcome, skip_checked)
	return true


# ------------------------------------------------------------------------------
# Grid UI, Tooltips & Selection
# ------------------------------------------------------------------------------

func _build_tile_grid_ui() -> void:
	if _hex_board == null:
		return
	_hex_board.build_grid(_mission_grid)
	var tm: Node = _get_tooltip_manager()
	if tm != null and tm.has_method("bind_control"):
		for htile: HexTile in _hex_board.get_all_tiles():
			tm.call("bind_control", htile, _build_hex_tooltip.bind(htile.coords))


func _on_tile_selected(coords: Vector2i) -> void:
	if _mission_state != MissionState.ACTIVE:
		return
	var tiles: Dictionary = _mission_grid.get("tiles", {})
	if not tiles.has(coords):
		return
	var tile_data: Dictionary = tiles[coords]
	if bool(tile_data.get("cleared", false)) or not bool(tile_data.get("revealed", false)):
		return

	if _hex_board != null:
		var prev_tile: HexTile = _hex_board.get_tile(_selected_tile_coords)
		if prev_tile != null:
			prev_tile.set_selected(false)
		var next_tile: HexTile = _hex_board.get_tile(coords)
		if next_tile != null:
			next_tile.set_selected(true)

	_selected_tile_coords = coords
	_play_sfx("tile_select")

	_update_hud()
	_refresh_challenge_and_squad_ui()

	var challenge: Dictionary = tile_data.get("challenge", {})
	_push_log({
		"type": "scouted",
		"x": coords.x,
		"y": coords.y,
		"challenge_id": str(challenge.get("id", "")),
		"challenge_fallback": str(challenge.get("name", "")),
	})


func get_remaining_sub_objectives() -> int:
	var tiles: Dictionary = _mission_grid.get("tiles", {}) as Dictionary
	var subs: Array = _mission_grid.get("sub_objective_coords", []) as Array
	var rem: int = 0
	for raw_c: Variant in subs:
		var c: Vector2i = raw_c as Vector2i
		if tiles.has(c) and not bool((tiles[c] as Dictionary).get("cleared", false)):
			rem += 1
	return rem


func is_objective_locked() -> bool:
	return get_remaining_sub_objectives() > 0


func _build_hex_tooltip(coords: Vector2i) -> Dictionary:
	var tiles: Dictionary = _mission_grid.get("tiles", {})
	if not tiles.has(coords):
		return {}
	var td: Dictionary = tiles[coords] as Dictionary
	var cleared: bool = bool(td.get("cleared", false))
	var revealed: bool = bool(td.get("revealed", false))
	var tile_type: String = str(td.get("tile_type", "open_terrain"))
	var fails: int = int(td.get("failed_attempts", 0))
	var gd: Node = _get_game_data()
	var retry_bonus: int = int(gd.get("retry_analyzed_bonus")) if gd != null else 10

	if not revealed and not cleared:
		return {
			"title": _t("tooltip.hex.fog_title"),
			"summary": _t("tooltip.hex.fog_summary"),
			"details": _t("tooltip.hex.fog_details", {"x": coords.x, "y": coords.y}),
			"accent_color": COLOR_ACCENT_CYAN,
		}
	if cleared:
		return {
			"title": _t("tooltip.hex.cleared_title"),
			"summary": _t("tooltip.hex.cleared_summary"),
			"details": _t("tooltip.hex.fog_details", {"x": coords.x, "y": coords.y}),
			"accent_color": Color(0.478, 0.898, 0.510),
		}

	var ch: Dictionary = td.get("challenge", {}) as Dictionary
	var ch_id: String = str(ch.get("id", ""))
	var ch_name: String = _data_str("challenge", ch_id, "name", str(ch.get("name", tile_type)))
	var tier: int = int(ch.get("tier", 1))
	var base_dmg: int = int(ch.get("fail_hp_damage", 2))
	var badge: String = TileButton.get_tile_badge_text(tile_type)
	var summary: String = _t("tooltip.hex.revealed_summary", {"type": badge})
	var details: String = _t("tooltip.hex.revealed_details", {
		"x": coords.x,
		"y": coords.y,
		"tier": tier,
		"damage": base_dmg,
		"fails": fails,
		"bonus": retry_bonus if fails > 0 else 0,
	})
	return {
		"title": ch_name,
		"summary": summary,
		"details": details,
		"accent_color": COLOR_ACCENT_GOLD if fails > 0 else COLOR_ACCENT_CYAN,
	}


func _build_radar_tooltip() -> Dictionary:
	var ref_coords: Vector2i = _selected_tile_coords if _selected_tile_coords != Vector2i(-1, -1) else _last_cleared_coords
	var dx: int = _objective_coords.x - ref_coords.x
	var dy: int = _objective_coords.y - ref_coords.y
	var dist: int = HexMath.hex_distance(ref_coords, _objective_coords)
	var dir_text: String = _t(_compute_compass_key(ref_coords, _objective_coords))
	return {
		"title": _t("tooltip.radar.title"),
		"summary": _t("hud.radar.bearing", {"direction": dir_text}),
		"details": _t("tooltip.radar.details", {
			"fx": ref_coords.x,
			"fy": ref_coords.y,
			"ox": _objective_coords.x,
			"oy": _objective_coords.y,
			"dx": dx,
			"dy": dy,
			"dist": dist,
		}),
		"accent_color": COLOR_ACCENT_GOLD,
	}


# ------------------------------------------------------------------------------
# Right Panel: Challenge Card (Top) + All 3 Soldiers with Inline Skills (Bottom)
# ------------------------------------------------------------------------------

func _refresh_challenge_and_squad_ui() -> void:
	_refresh_challenge_card()
	_rebuild_squad_skills_ui()


func _refresh_challenge_card() -> void:
	var tiles: Dictionary = _mission_grid.get("tiles", {})
	var has_active_tile: bool = _selected_tile_coords != Vector2i(-1, -1) and tiles.has(_selected_tile_coords)
	if not has_active_tile or _squad.is_empty():
		var fog_tex: Texture2D = AssetLibrary.get_tile_texture("fog")
		_challenge_portrait.texture = fog_tex
		_challenge_portrait.visible = (fog_tex != null)
		_challenge_situation_btn.disabled = true
		_challenge_expand_badge.visible = false
		_challenge_title.text = _t("challenge.empty.title")
		_challenge_badge.text = _t("challenge.empty.badge")
		_challenge_badge.add_theme_color_override("font_color", COLOR_ACCENT_CYAN)
		_challenge_desc.text = _t("challenge.empty.desc")
		_challenge_penalty.text = _t("challenge.empty.hint")
		return

	var tile_data: Dictionary = tiles[_selected_tile_coords]
	var challenge: Dictionary = tile_data.get("challenge", {})
	var challenge_id: String = str(challenge.get("id", ""))
	var failed_attempts: int = int(tile_data.get("failed_attempts", 0))
	var tile_type: String = str(tile_data.get("tile_type", ""))

	var portrait_tex: Texture2D = AssetLibrary.get_challenge_portrait(challenge_id, tile_type)
	_challenge_portrait.texture = portrait_tex
	_challenge_portrait.visible = (portrait_tex != null)
	_challenge_situation_btn.disabled = false
	_challenge_expand_badge.visible = true
	_challenge_expand_label.text = _t("mission.situation.expand_badge")

	var gd: Node = _get_game_data()
	var retry_bonus: int = int(gd.get("retry_analyzed_bonus")) if gd != null else 10

	_challenge_title.text = _data_str("challenge", challenge_id, "name", str(challenge.get("name", "")))
	if failed_attempts > 0:
		_challenge_badge.text = _t("tile.badge.analyzed", {"bonus": retry_bonus}, "badge")
		_challenge_badge.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
	else:
		_challenge_badge.text = TileButton.get_tile_badge_text(tile_type)
		_challenge_badge.add_theme_color_override("font_color", COLOR_ACCENT_CYAN)

	_challenge_desc.text = _data_str("challenge", challenge_id, "description", str(challenge.get("description", "")))

	var base_fail_dmg: int = int(challenge.get("fail_hp_damage", 2))
	_challenge_penalty.text = _t("challenge.penalty.base", {
		"damage": base_fail_dmg,
		"bonus": retry_bonus,
	})
	if coords_is_objective(_selected_tile_coords) and is_objective_locked():
		_challenge_penalty.text = _t("mission.objective_locked_relays", {"count": get_remaining_sub_objectives()})


func _rebuild_squad_skills_ui() -> void:
	_clear_children(_squad_skills_container)
	_soldier_skill_buttons.clear()

	var tiles: Dictionary = _mission_grid.get("tiles", {})
	var has_active_tile: bool = _selected_tile_coords != Vector2i(-1, -1) and tiles.has(_selected_tile_coords)
	var tile_data: Dictionary = tiles[_selected_tile_coords] as Dictionary if has_active_tile else {}
	var challenge: Dictionary = tile_data.get("challenge", {}) as Dictionary if has_active_tile else {}
	var failed_attempts: int = int(tile_data.get("failed_attempts", 0)) if has_active_tile else 0

	var gd: Node = _get_game_data()

	for i: int in range(_squad.size()):
		var soldier: Dictionary = _squad[i]
		var hp: int = int(soldier.get("hp", 0))
		var max_hp: int = maxi(1, int(soldier.get("max_hp", 10)))
		var is_ko: bool = (hp <= 0)
		var role_id: String = str(soldier.get("role", "assault"))
		var role_color: Color = ROLE_COLORS.get(role_id, COLOR_ACCENT_CYAN)

		var card := PanelContainer.new()
		var bg_col: Color = Color(0.16, 0.10, 0.14) if is_ko else COLOR_CARD_BG
		var bd_col: Color = Color(0.68, 0.22, 0.26) if is_ko else role_color.lerp(COLOR_ACCENT_CYAN, 0.25)
		card.add_theme_stylebox_override("panel", _make_flat_box(bg_col, bd_col, 2, 10))

		var margin := MarginContainer.new()
		margin.add_theme_constant_override("margin_left", 10)
		margin.add_theme_constant_override("margin_right", 10)
		margin.add_theme_constant_override("margin_top", 8)
		margin.add_theme_constant_override("margin_bottom", 8)
		card.add_child(margin)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		margin.add_child(row)

		# Left: Soldier portrait + name/role/HP
		var soldier_info := HBoxContainer.new()
		soldier_info.custom_minimum_size = Vector2(204, 0)
		soldier_info.add_theme_constant_override("separation", 8)
		row.add_child(soldier_info)

		var portrait_tex: Texture2D = AssetLibrary.get_role_portrait(role_id)
		if portrait_tex != null:
			var pt := TextureRect.new()
			pt.custom_minimum_size = Vector2(64, 64)
			pt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			pt.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			pt.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			pt.texture = portrait_tex
			if is_ko:
				pt.modulate = Color(0.45, 0.45, 0.50, 0.60)
			soldier_info.add_child(pt)

		var meta := VBoxContainer.new()
		meta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		meta.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		meta.add_theme_constant_override("separation", 3)
		soldier_info.add_child(meta)

		var name_lbl := Label.new()
		name_lbl.text = str(soldier.get("name", ""))
		name_lbl.add_theme_font_size_override("font_size", 15)
		name_lbl.add_theme_color_override("font_color", Color(0.65, 0.65, 0.72) if is_ko else Color.WHITE)
		meta.add_child(name_lbl)

		var role_lbl := Label.new()
		role_lbl.text = _t("squad.status.ko") if is_ko else _get_soldier_role_label(soldier)
		role_lbl.add_theme_font_size_override("font_size", 11)
		role_lbl.add_theme_color_override("font_color", Color(1.0, 0.42, 0.42) if is_ko else role_color.lightened(0.30))
		meta.add_child(role_lbl)

		var hp_bar := ProgressBar.new()
		hp_bar.min_value = 0.0
		hp_bar.max_value = float(max_hp)
		hp_bar.value = float(hp)
		hp_bar.show_percentage = false
		hp_bar.custom_minimum_size = Vector2(0, 10)
		var hp_ratio: float = float(hp) / float(max_hp)
		var fill_color: Color = Color(0.478, 0.898, 0.510)
		if hp_ratio <= 0.35:
			fill_color = Color(0.902, 0.224, 0.275)
		elif hp_ratio <= 0.65:
			fill_color = COLOR_ACCENT_GOLD
		hp_bar.add_theme_stylebox_override("background", _make_flat_box(Color(0.06, 0.11, 0.19), Color(0.22, 0.36, 0.52), 1, 4))
		hp_bar.add_theme_stylebox_override("fill", _make_flat_box(fill_color, fill_color.lightened(0.2), 0, 4))
		meta.add_child(hp_bar)

		var hp_lbl := Label.new()
		hp_lbl.text = _t("squad.hp.ko", {"max_hp": max_hp}) if is_ko else _t("squad.hp.active", {"hp": hp, "max_hp": max_hp})
		hp_lbl.add_theme_font_size_override("font_size", 11)
		hp_lbl.add_theme_color_override("font_color", Color(1.0, 0.45, 0.45) if is_ko else Color(0.92, 0.96, 1.0))
		meta.add_child(hp_lbl)

		# Active passive aura badges beneath soldier header
		var eq_passives: Array = soldier.get("equipped_passives", []) as Array
		if not eq_passives.is_empty():
			var p_row := HBoxContainer.new()
			p_row.add_theme_constant_override("separation", 4)
			for raw_pid: Variant in eq_passives:
				var pid: String = str(raw_pid)
				var p_icon := TextureRect.new()
				p_icon.custom_minimum_size = Vector2(20, 20)
				p_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				p_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				p_icon.texture = AssetLibrary.get_skill_icon(pid)
				p_icon.mouse_filter = Control.MOUSE_FILTER_PASS
				if is_ko:
					p_icon.modulate = Color(0.45, 0.45, 0.50, 0.45)
				var tm_p: Node = _get_tooltip_manager()
				if tm_p != null and tm_p.has_method("bind_control"):
					var pdef: Dictionary = gd.call("get_skill", pid) as Dictionary if gd != null else {}
					tm_p.call("bind_control", p_icon, func() -> Dictionary:
						return {
							"title": _data_str("skill", pid, "name", str(pdef.get("name", pid))),
							"summary": _data_str("skill", pid, "description", str(pdef.get("description", ""))),
							"details": _t("tooltip.passive.ko_disabled") if is_ko else _t("tooltip.passive.active"),
							"accent_color": Color(0.32, 0.88, 0.62),
						}
					)
				p_row.add_child(p_icon)
			meta.add_child(p_row)

		# Right: Inline row of up to 4 compact square/pill skill buttons
		var skills_row := HBoxContainer.new()
		skills_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		skills_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		skills_row.add_theme_constant_override("separation", 6)
		row.add_child(skills_row)

		var s_btns: Array = []
		if has_active_tile:
			var previews: Array[Dictionary] = _resolver.evaluate_soldier_skills(soldier, challenge, failed_attempts, _difficulty_tier, _squad, _mission_state_data)
			for preview: Dictionary in previews:
				var btn: Button = _build_inline_skill_button(i, soldier, preview, true, is_ko)
				skills_row.add_child(btn)
				s_btns.append(btn)
		else:
			for raw_sid: Variant in soldier.get("equipped_skills", []):
				var sid: String = str(raw_sid)
				var sdef: Dictionary = gd.call("get_skill", sid) if gd != null else {}
				if sdef.is_empty():
					continue
				var has_cons: bool = (sdef.get("consumable", null) is Dictionary)
				var charges_rem: int = int((soldier.get("mission_charges", {}) as Dictionary).get(sid, 0)) if has_cons else -1
				var dummy_preview: Dictionary = {
					"skill_id": sid,
					"skill_name": _data_str("skill", sid, "name", str(sdef.get("name", sid))),
					"approach_label": "",
					"chance": -1,
					"color_band": "none",
					"is_great_match": false,
					"is_bad_match": false,
					"can_use": false,
					"uses_consumable": has_cons,
					"charges_remaining": charges_rem,
					"breakdown": {},
				}
				var btn: Button = _build_inline_skill_button(i, soldier, dummy_preview, false, is_ko)
				skills_row.add_child(btn)
				s_btns.append(btn)

		_soldier_skill_buttons.append(s_btns)
		_squad_skills_container.add_child(card)


func _build_inline_skill_button(
	soldier_index: int,
	soldier: Dictionary,
	preview: Dictionary,
	has_tile: bool,
	soldier_ko: bool
) -> Button:
	var skill_id: String = str(preview.get("skill_id", ""))
	var chance: int = int(preview.get("chance", -1))
	var color_band: String = str(preview.get("color_band", "none"))
	var is_great: bool = bool(preview.get("is_great_match", false))
	var is_bad: bool = bool(preview.get("is_bad_match", false))
	var is_prominent: bool = bool(preview.get("is_prominent_counter", false))
	var cd_rem: int = int(preview.get("cooldown_remaining", 0))
	var role_aff: String = str(preview.get("role_affinity", str(soldier.get("role", "assault"))))
	var can_use: bool = bool(preview.get("can_use", false)) and has_tile
	var uses_consumable: bool = bool(preview.get("uses_consumable", false))
	var charges_remaining: int = int(preview.get("charges_remaining", -1))

	var btn := Button.new()
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(88, 88)
	btn.disabled = (not can_use) or soldier_ko or (_mission_state != MissionState.ACTIVE)
	btn.mouse_default_cursor_shape = Control.CURSOR_ARROW if btn.disabled else Control.CURSOR_POINTING_HAND
	btn.pressed.connect(_on_soldier_skill_pressed.bind(soldier_index, skill_id))

	var band_color: Color = BAND_COLORS.get(color_band, Color(0.28, 0.36, 0.48))
	var aff_color: Color = AssetLibrary.get_role_color(role_aff)
	var bg_color: Color = Color(0.09, 0.14, 0.21) if btn.disabled else band_color.darkened(0.24)
	var border_color: Color = COLOR_ACCENT_GOLD if (is_prominent and not btn.disabled) else (Color(0.22, 0.30, 0.42) if btn.disabled else aff_color.lerp(band_color.lightened(0.35), 0.45))
	UiButtonStyler.style_button_with_disabled(
		btn,
		bg_color, border_color,
		bg_color.lightened(0.14), COLOR_ACCENT_CYAN,
		bg_color.darkened(0.08), COLOR_ACCENT_GOLD,
		Color(0.09, 0.13, 0.19), Color(0.22, 0.28, 0.38),
		2, 8, 8.0, 6.0
	)

	var center_vbox := VBoxContainer.new()
	center_vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	center_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	center_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center_vbox.add_theme_constant_override("separation", 3)
	btn.add_child(center_vbox)

	var skill_tex: Texture2D = AssetLibrary.get_skill_icon(skill_id)
	if skill_tex != null:
		var icon_rect := TextureRect.new()
		icon_rect.custom_minimum_size = Vector2(36, 36)
		icon_rect.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon_rect.texture = skill_tex
		if btn.disabled:
			icon_rect.modulate = Color(0.55, 0.58, 0.65, 0.65)
		center_vbox.add_child(icon_rect)

	var chance_lbl := Label.new()
	chance_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chance_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	chance_lbl.text = _t("skill.chance_pct", {"chance": chance}) if has_tile else _t("skill.chance_placeholder")
	chance_lbl.add_theme_font_size_override("font_size", 15)
	chance_lbl.add_theme_color_override("font_color", Color(0.58, 0.63, 0.72) if btn.disabled else band_color.lightened(0.60))
	center_vbox.add_child(chance_lbl)

	# Corner badge: Prominent COUNTER! or Great Match (★) or Poor Match (!)
	if has_tile and is_prominent:
		var c_badge := Label.new()
		c_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		c_badge.set_anchors_preset(Control.PRESET_TOP_LEFT)
		c_badge.position = Vector2(5.0, 2.0)
		c_badge.text = _t("skill.badge.counter", {}, "badge")
		c_badge.add_theme_font_size_override("font_size", 10)
		c_badge.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
		c_badge.add_theme_color_override("font_outline_color", Color(0.06, 0.10, 0.16))
		c_badge.add_theme_constant_override("outline_size", 3)
		btn.add_child(c_badge)
	elif has_tile and (is_great or is_bad):
		var match_badge := Label.new()
		match_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		match_badge.set_anchors_preset(Control.PRESET_TOP_LEFT)
		match_badge.position = Vector2(6.0, 2.0)
		match_badge.text = _t("skill.icon.great_match", {}, "badge") if is_great else _t("skill.icon.poor_match", {}, "badge")
		match_badge.add_theme_font_size_override("font_size", 13)
		match_badge.add_theme_color_override("font_color", Color(0.478, 0.898, 0.510) if is_great else Color(1.0, 0.55, 0.45))
		match_badge.add_theme_color_override("font_outline_color", Color(0.06, 0.10, 0.16))
		match_badge.add_theme_constant_override("outline_size", 3)
		btn.add_child(match_badge)

	# Cooldown overlay badge (Advanced skills)
	if has_tile and cd_rem > 0:
		var cd_badge := Label.new()
		cd_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cd_badge.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		cd_badge.offset_left = -44.0
		cd_badge.offset_right = -5.0
		cd_badge.offset_top = -18.0
		cd_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		cd_badge.text = _t("skill.badge.cd", {"count": cd_rem}, "cooldown")
		cd_badge.add_theme_font_size_override("font_size", 11)
		cd_badge.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
		cd_badge.add_theme_color_override("font_outline_color", Color(0.06, 0.10, 0.16))
		cd_badge.add_theme_constant_override("outline_size", 3)
		btn.add_child(cd_badge)

	# Corner badge: consumable charges (e.g., 3/3)
	if uses_consumable:
		var max_charges: int = _get_skill_max_charges(skill_id)
		var ch_badge := Label.new()
		ch_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ch_badge.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		ch_badge.offset_left = -36.0
		ch_badge.offset_right = -5.0
		ch_badge.offset_top = 3.0
		ch_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		ch_badge.text = "%d/%d" % [maxi(0, charges_remaining), max_charges]
		ch_badge.add_theme_font_size_override("font_size", 11)
		ch_badge.add_theme_color_override("font_color", Color(1.0, 0.45, 0.45) if charges_remaining <= 0 else COLOR_ACCENT_CYAN)
		ch_badge.add_theme_color_override("font_outline_color", Color(0.06, 0.10, 0.16))
		ch_badge.add_theme_constant_override("outline_size", 3)
		btn.add_child(ch_badge)

	var tm: Node = _get_tooltip_manager()
	if tm != null and tm.has_method("bind_control"):
		tm.call("bind_control", btn, func() -> Dictionary:
			return _build_skill_tooltip(soldier, preview, has_tile)
		)

	return btn


func _build_skill_tooltip(soldier: Dictionary, preview: Dictionary, has_tile: bool) -> Dictionary:
	var skill_id: String = str(preview.get("skill_id", ""))
	var skill_name: String = str(preview.get("skill_name", skill_id))
	var uses_cons: bool = bool(preview.get("uses_consumable", false))
	var charges_rem: int = int(preview.get("charges_remaining", -1))
	var max_charges: int = _get_skill_max_charges(skill_id)
	var base_stock: int = _get_base_consumable_stock(skill_id)

	var summary_lines: Array[String] = []
	if not has_tile:
		summary_lines.append(_t("tooltip.skill.no_hex_selected"))
	else:
		summary_lines.append(_t("tooltip.skill.approach_line", {
			"approach": str(preview.get("approach_label", "")),
			"chance": int(preview.get("chance", 10)),
		}))
		if bool(preview.get("is_great_match", false)):
			summary_lines.append(_t("skill.badge.great_match", {}, "badge"))
		elif bool(preview.get("is_bad_match", false)):
			summary_lines.append(_t("skill.badge.poor_match", {}, "badge"))
	if uses_cons:
		var ch_txt: String = _tn("skill.charge_count_one", "skill.charge_count_many", charges_rem, {"count": charges_rem}, "consumable_charge")
		var ratio: String = _t("skill.charges_ratio", {"charges_text": ch_txt, "max_charges": max_charges}, "consumable_charge")
		if base_stock >= 0:
			summary_lines.append(_t("skill.charges_with_stock", {"charges": ratio, "stock": base_stock}, "consumable_charge"))
		else:
			summary_lines.append(ratio)
	if has_tile and not bool(preview.get("can_use", false)):
		summary_lines.append(str(preview.get("unavailable_reason", _t("skill.unavailable_default"))))

	var details: String = ""
	if has_tile:
		var bd: Dictionary = preview.get("breakdown", {}) as Dictionary
		details = _t("skill.tooltip.breakdown_expanded", {
			"soldier": str(soldier.get("name", "")),
			"base": int(bd.get("base", 40)),
			"attr": int(bd.get("attribute_bonus", 0)),
			"skill": int(bd.get("skill_bonus", 0)),
			"consumable": int(bd.get("consumable_bonus", 0)),
			"gear": int(bd.get("gear_bonus", 0)),
			"match": int(bd.get("great_match_bonus", 0)),
			"analyzed": int(bd.get("analyzed_bonus", 0)),
			"diff": int(bd.get("effective_difficulty", 0)),
			"chance": int(preview.get("chance", 10)),
		})
		var p_bonus: int = int(bd.get("prominent_bonus", 0))
		if p_bonus > 0:
			details += "\n" + _t("tooltip.skill.prominent_line", {"bonus": p_bonus})
		var p_sources: Array = preview.get("passive_sources", []) as Array
		for raw_src: Variant in p_sources:
			var src: Dictionary = raw_src as Dictionary
			var scb: int = int(src.get("chance_bonus", 0))
			var sdr: int = int(src.get("fail_damage_reduction", 0))
			var saa: int = int(src.get("analyzed_retry_bonus_add", 0))
			if scb > 0:
				details += "\n" + _t("tooltip.skill.passive_chance_line", {"soldier": str(src.get("soldier_name", "")), "skill": str(src.get("skill_name", "")), "bonus": scb})
			if sdr > 0:
				details += "\n" + _t("tooltip.skill.passive_dr_line", {"soldier": str(src.get("soldier_name", "")), "skill": str(src.get("skill_name", "")), "dr": sdr})
			if saa > 0:
				details += "\n" + _t("tooltip.skill.passive_analyzed_line", {"soldier": str(src.get("soldier_name", "")), "skill": str(src.get("skill_name", "")), "bonus": saa})

	var band: String = str(preview.get("color_band", "none"))
	var accent: Color = BAND_COLORS.get(band, COLOR_ACCENT_CYAN)
	return {
		"title": skill_name,
		"summary": "\n".join(summary_lines),
		"details": details,
		"accent_color": accent.lightened(0.25),
	}


func _get_skill_max_charges(skill_id: String) -> int:
	var gd: Node = _get_game_data()
	if gd == null:
		return 3
	var skill_def: Dictionary = gd.call("get_skill", skill_id)
	var consumable_raw: Variant = skill_def.get("consumable", null)
	if typeof(consumable_raw) == TYPE_DICTIONARY:
		return int((consumable_raw as Dictionary).get("max_charges_per_mission", 3))
	return 3


func _get_base_consumable_stock(skill_id: String) -> int:
	if _run_state == null:
		return -1
	var gd: Node = _get_game_data()
	if gd == null:
		return -1
	var skill_def: Dictionary = gd.call("get_skill", skill_id)
	var consumable_raw: Variant = skill_def.get("consumable", null)
	if typeof(consumable_raw) == TYPE_DICTIONARY:
		var cid: String = str((consumable_raw as Dictionary).get("consumable_id", ""))
		if not cid.is_empty():
			return int(_run_state.storage.get(cid, 0))
	return -1


func _get_soldier_role_label(soldier: Dictionary) -> String:
	var role_key: String = str(soldier.get("role_key", ""))
	if not role_key.is_empty():
		return _t(role_key, {}, "role")
	var role_id: String = str(soldier.get("role", "assault"))
	var gd: Node = _get_game_data()
	var role_def: Dictionary = gd.call("get_role", role_id) if gd != null else {}
	return _data_str("role", role_id, "name", str(role_def.get("name", role_id.capitalize())))


# ------------------------------------------------------------------------------
# Challenge Resolution & Mission End
# ------------------------------------------------------------------------------

func coords_is_objective(coords: Vector2i) -> bool:
	return coords == _objective_coords


func _on_soldier_skill_pressed(soldier_index: int, skill_id: String) -> void:
	if _mission_state != MissionState.ACTIVE:
		return
	if soldier_index < 0 or soldier_index >= _squad.size():
		return
	var tiles: Dictionary = _mission_grid.get("tiles", {})
	if not tiles.has(_selected_tile_coords):
		return
	var tile_data: Dictionary = tiles[_selected_tile_coords]
	if bool(tile_data.get("cleared", false)):
		return
	if coords_is_objective(_selected_tile_coords) and is_objective_locked():
		_play_sfx("ui_cancel")
		_push_log({"type": "objective_locked", "count": get_remaining_sub_objectives()})
		return

	var soldier: Dictionary = _squad[soldier_index]
	if int(soldier.get("hp", 0)) <= 0:
		return

	var gd: Node = _get_game_data()
	var skill: Dictionary = gd.call("get_skill", skill_id) if gd != null else {}
	var challenge: Dictionary = tile_data.get("challenge", {})
	var failed_attempts: int = int(tile_data.get("failed_attempts", 0))

	var outcome: Dictionary = _resolver.resolve_attempt(
		soldier, skill, challenge, failed_attempts, _difficulty_tier, _obtained_alien_tech_ids, _squad, _mission_state_data
	)
	if not bool(outcome.get("executed", false)):
		_play_sfx("ui_cancel")
		_push_log({"type": "blocked", "reason": str(outcome.get("reason", _t("skill.unavailable_default")))})
		return

	_play_skill_sfx(skill)

	var tile_type: String = str(tile_data.get("tile_type", ""))
	if _mission_summary != null:
		_mission_summary.record_attempt(soldier, challenge, tile_type, outcome)

	var soldier_name: String = str(soldier.get("name", ""))
	var soldier_gender: String = str(soldier.get("gender", "m"))
	var challenge_id: String = str(challenge.get("id", ""))
	var roll: int = int(outcome.get("roll", 0))
	var chance: int = int(outcome.get("chance", 0))

	if bool(outcome.get("success", false)):
		_handle_tile_success(tile_data, outcome, soldier_name, soldier_gender, skill_id, challenge_id, roll, chance, soldier, skill, challenge)
	else:
		_handle_tile_failure(tile_data, outcome, soldier_name, soldier_gender, skill_id, challenge_id, roll, chance, soldier, skill, challenge)

	_update_hud()
	_refresh_challenge_and_squad_ui()


func _handle_tile_success(
	tile_data: Dictionary,
	outcome: Dictionary,
	soldier_name: String,
	soldier_gender: String,
	skill_id: String,
	challenge_id: String,
	roll: int,
	chance: int,
	soldier: Dictionary = {},
	skill: Dictionary = {},
	challenge: Dictionary = {}
) -> void:
	var coords: Vector2i = tile_data["coords"] as Vector2i
	tile_data["cleared"] = true
	tile_data["revealed"] = true
	_last_cleared_coords = coords

	if _hex_board != null:
		var cleared_hex: HexTile = _hex_board.get_tile(coords)
		if cleared_hex != null:
			cleared_hex.set_tile_state(HexTile.TileState.CLEARED)

	var xp_gained: int = int(outcome.get("xp_gained", 0))
	var credits_gained: int = int(outcome.get("credits_gained", 0))
	_mission_xp += xp_gained
	_mission_credits += credits_gained
	_tiles_cleared_count += 1

	var entry: Dictionary = {
		"type": "success",
		"soldier": soldier_name,
		"gender": soldier_gender,
		"skill_id": skill_id,
		"challenge_id": challenge_id,
		"roll": roll,
		"chance": chance,
		"xp": xp_gained,
		"credits": credits_gained,
	}

	var alien_tech_loot: Dictionary = outcome.get("alien_tech_loot", {}) as Dictionary
	var got_loot: bool = (str(tile_data.get("tile_type", "")) == "loot_cache")
	if not alien_tech_loot.is_empty():
		got_loot = true
		var item_id: String = str(alien_tech_loot.get("item_id", ""))
		if bool(alien_tech_loot.get("is_duplicate", false)):
			entry["tech_dup_id"] = item_id
			entry["tech_dup_credits"] = int(alien_tech_loot.get("credits_awarded", 0))
		else:
			_obtained_alien_tech_ids.append(item_id)
			entry["tech_new_id"] = item_id

	_push_log(entry)
	if bool(tile_data.get("is_sub_objective", false)):
		var rem_sub: int = get_remaining_sub_objectives()
		if rem_sub > 0:
			_push_log({"type": "sub_objective_cleared", "count": rem_sub})
		else:
			_push_log({"type": "objective_unlocked"})

	var is_objective: bool = (coords == _objective_coords or str(tile_data.get("tile_type", "")) == "objective")
	_play_sfx("mission_victory" if is_objective else "challenge_success")
	if got_loot:
		_play_sfx("loot_pickup")
	if _screen_shaker != null:
		_screen_shaker.add_trauma(0.55 if is_objective else 0.20)

	if _popup_layer != null:
		var pop_pos: Vector2 = _hex_board.get_tile_global_center(coords) if _hex_board != null else global_position + size * 0.5
		var delay: float = 0.0
		_popup_layer.spawn_popup(_t("popup.cleared"), pop_pos, "success", delay)
		delay += 0.14
		if xp_gained > 0:
			_popup_layer.spawn_popup(_t("popup.xp", {"xp": xp_gained}), pop_pos + Vector2(0.0, -10.0), "xp", delay)
			delay += 0.14
		if credits_gained > 0:
			_popup_layer.spawn_popup(_t("popup.credits", {"credits": credits_gained}), pop_pos + Vector2(0.0, -18.0), "credits", delay)
			delay += 0.14
		if entry.has("tech_new_id"):
			_popup_layer.spawn_popup(_t("popup.new_tech"), pop_pos + Vector2(0.0, -26.0), "tech", delay)
		elif entry.has("tech_dup_credits"):
			_popup_layer.spawn_popup(_t("popup.credits", {"credits": int(entry["tech_dup_credits"])}), pop_pos + Vector2(0.0, -26.0), "credits", delay)

	var newly_revealed: int = _reveal_orthogonal_neighbors(coords)
	if newly_revealed > 0:
		_push_log({"type": "reveal", "count": newly_revealed})

	_selected_tile_coords = Vector2i(-1, -1)

	var shown_comic: bool = _maybe_present_comic(challenge, skill, outcome, soldier)
	if is_objective:
		if shown_comic:
			_pending_end_state = MissionState.VICTORY
		else:
			_trigger_mission_end(MissionState.VICTORY)


func _handle_tile_failure(
	tile_data: Dictionary,
	outcome: Dictionary,
	soldier_name: String,
	soldier_gender: String,
	skill_id: String,
	challenge_id: String,
	roll: int,
	chance: int,
	soldier: Dictionary = {},
	skill: Dictionary = {},
	challenge: Dictionary = {}
) -> void:
	var coords: Vector2i = tile_data["coords"] as Vector2i
	var new_fails: int = int(outcome.get("new_tile_failed_attempts", 1))
	var dmg: int = int(outcome.get("damage_taken", 1))
	var rem_hp: int = int(outcome.get("remaining_hp", 0))
	var gd: Node = _get_game_data()
	var analyzed_bonus: int = int(outcome.get("next_attempt_analyzed_bonus", int(gd.get("retry_analyzed_bonus")) if gd != null else 10))
	var ko: bool = bool(outcome.get("knocked_out_for_run", false))

	tile_data["failed_attempts"] = new_fails
	if _hex_board != null:
		var failed_hex: HexTile = _hex_board.get_tile(coords)
		if failed_hex != null:
			failed_hex.set_failed_attempts(new_fails)

	_push_log({
		"type": "failure",
		"soldier": soldier_name,
		"gender": soldier_gender,
		"skill_id": skill_id,
		"challenge_id": challenge_id,
		"roll": roll,
		"chance": chance,
		"damage": dmg,
		"hp": rem_hp,
		"bonus": analyzed_bonus,
		"ko": ko,
	})

	_play_sfx("soldier_ko" if ko else "challenge_fail")
	if _screen_shaker != null:
		_screen_shaker.add_trauma(0.85 if ko else 0.55)

	if _popup_layer != null:
		var pop_pos: Vector2 = _hex_board.get_tile_global_center(coords) if _hex_board != null else global_position + size * 0.5
		var delay: float = 0.0
		_popup_layer.spawn_popup(_t("popup.damage", {"damage": dmg}), pop_pos, "damage", delay)
		delay += 0.16
		if new_fails == 1:
			_popup_layer.spawn_popup(_t("popup.analyzed", {"bonus": analyzed_bonus}), pop_pos + Vector2(0.0, -14.0), "analyzed", delay)
			delay += 0.16
		if ko:
			_popup_layer.spawn_popup(_t("popup.ko"), pop_pos + Vector2(0.0, -24.0), "ko", delay)

	var shown_comic: bool = _maybe_present_comic(challenge, skill, outcome, soldier)
	if ko:
		var next_alive: int = _find_first_alive_soldier()
		if next_alive == -1:
			if shown_comic:
				_pending_end_state = MissionState.SQUAD_KO
			else:
				_trigger_mission_end(MissionState.SQUAD_KO)
		else:
			if shown_comic:
				_pending_retry_tip = true
			else:
				tutorial_trigger_requested.emit("mission_retry_retreat")
	else:
		if shown_comic:
			_pending_retry_tip = true
		else:
			tutorial_trigger_requested.emit("mission_retry_retreat")


func _reveal_orthogonal_neighbors(center: Vector2i) -> int:
	var tiles: Dictionary = _mission_grid.get("tiles", {})
	var cols: int = int(_mission_grid.get("width", 5))
	var rows: int = int(_mission_grid.get("height", 5))
	var revealed_count: int = 0
	for n_coords: Vector2i in HexMath.get_neighbors(center, cols, rows):
		if not tiles.has(n_coords):
			continue
		var n_tile: Dictionary = tiles[n_coords]
		if not bool(n_tile.get("revealed", false)):
			n_tile["revealed"] = true
			if _hex_board != null:
				var hex_tile: HexTile = _hex_board.get_tile(n_coords)
				if hex_tile != null:
					hex_tile.set_tile_state(HexTile.TileState.REVEALED)
			revealed_count += 1
	if _hex_board != null:
		_hex_board.refresh_all_masks(tiles)
	return revealed_count


func _find_first_alive_soldier() -> int:
	for i: int in range(_squad.size()):
		if int(_squad[i].get("hp", 0)) > 0:
			return i
	return -1


func _on_retreat_pressed() -> void:
	if _mission_state != MissionState.ACTIVE:
		return
	_play_sfx("ui_cancel")
	_trigger_mission_end(MissionState.RETREATED)


func _on_debrief_continue() -> void:
	_post_mission_screen.visible = false
	mission_completed.emit(_last_summary, _mission_site_id)


func _trigger_mission_end(end_state: MissionState) -> void:
	_mission_state = end_state
	_retreat_button.disabled = true
	var margin_node: MarginContainer = $MarginContainer
	margin_node.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if _screen_shaker != null:
		_screen_shaker.reset()
	if _hex_board != null:
		var sel_hex: HexTile = _hex_board.get_tile(_selected_tile_coords)
		if sel_hex != null:
			sel_hex.set_selected(false)
	_selected_tile_coords = Vector2i(-1, -1)

	var summary_outcome: MissionSummary.Outcome = MissionSummary.Outcome.VICTORY
	match end_state:
		MissionState.VICTORY:
			summary_outcome = MissionSummary.Outcome.VICTORY
			_push_log({"type": "victory", "xp": _mission_xp, "credits": _mission_credits, "count": _tiles_cleared_count})
		MissionState.RETREATED:
			summary_outcome = MissionSummary.Outcome.RETREAT
			_push_log({"type": "retreat", "xp": _mission_xp, "count": _tiles_cleared_count})
		MissionState.SQUAD_KO:
			summary_outcome = MissionSummary.Outcome.SQUAD_KO
			_push_log({"type": "squad_ko"})

	_update_hud()
	_refresh_challenge_and_squad_ui()

	if _mission_summary != null:
		_last_summary = _mission_summary.finalize(summary_outcome, _squad)
		_post_mission_screen.display_summary(_last_summary)


# ------------------------------------------------------------------------------
# HUD, Radar Compass & Action Log
# ------------------------------------------------------------------------------

func _update_hud() -> void:
	var ref_coords: Vector2i = _selected_tile_coords if _selected_tile_coords != Vector2i(-1, -1) else _last_cleared_coords
	if _mission_state == MissionState.VICTORY:
		_radar_label.text = _t("hud.radar.secured")
	else:
		_radar_label.text = _t("hud.radar.bearing", {"direction": _t(_compute_compass_key(ref_coords, _objective_coords))})

	_xp_label.text = _t("hud.tally.xp", {"xp": _mission_xp})
	_credits_label.text = _t("hud.tally.credits", {"credits": _mission_credits})
	_progress_label.text = _t("hud.tally.progress", {
		"cleared": _tiles_cleared_count,
		"tech": _obtained_alien_tech_ids.size(),
	})


func _compute_compass_key(from_coords: Vector2i, to_coords: Vector2i) -> String:
	return HexMath.get_compass_direction_key(from_coords, to_coords)


func _push_log(entry: Dictionary) -> void:
	_log_entries.append(entry)
	_action_log.append_text(_render_log_entry(entry) + "\n")


func _rerender_action_log() -> void:
	_action_log.clear()
	for entry: Dictionary in _log_entries:
		_action_log.append_text(_render_log_entry(entry) + "\n")


func _render_log_entry(entry: Dictionary) -> String:
	var gd: Node = _get_game_data()
	match str(entry.get("type", "")):
		"deployed":
			return _t("log.mission_deployed")
		"tech_bank":
			var cnt: int = int(entry.get("count", 0))
			return _tn("log.tech_bank_one", "log.tech_bank_many", cnt, {"count": cnt})
		"scouted":
			var cid: String = str(entry.get("challenge_id", ""))
			return _t("log.tile_scouted", {
				"x": int(entry.get("x", 0)),
				"y": int(entry.get("y", 0)),
				"challenge": _data_str("challenge", cid, "name", str(entry.get("challenge_fallback", ""))),
			})
		"blocked":
			return _t("log.skill_blocked", {"reason": str(entry.get("reason", ""))})
		"success":
			var sid: String = str(entry.get("skill_id", ""))
			var cid: String = str(entry.get("challenge_id", ""))
			var sdef: Dictionary = gd.call("get_skill", sid) if gd != null else {}
			var cdef: Dictionary = gd.call("get_challenge", cid) if gd != null else {}
			var line: String = _tg("log.tile_success", str(entry.get("gender", "m")), {
				"soldier": str(entry.get("soldier", "")),
				"skill": _data_str("skill", sid, "name", str(sdef.get("name", sid))),
				"challenge": _data_str("challenge", cid, "name", str(cdef.get("name", cid))),
				"roll": int(entry.get("roll", 0)),
				"chance": int(entry.get("chance", 0)),
				"xp": int(entry.get("xp", 0)),
				"credits": int(entry.get("credits", 0)),
			})
			if entry.has("tech_dup_id"):
				var tid: String = str(entry.get("tech_dup_id", ""))
				var item: Dictionary = gd.call("get_alien_tech", tid) if gd != null else {}
				line += " " + _t("log.alien_tech_duplicate", {
					"item": _data_str("alien_tech", tid, "name", str(item.get("name", tid))),
					"credits": int(entry.get("tech_dup_credits", 0)),
				})
			elif entry.has("tech_new_id"):
				var tid: String = str(entry.get("tech_new_id", ""))
				var item: Dictionary = gd.call("get_alien_tech", tid) if gd != null else {}
				line += " " + _t("log.alien_tech_new", {
					"item": _data_str("alien_tech", tid, "name", str(item.get("name", tid))),
				})
			return line
		"reveal":
			var cnt: int = int(entry.get("count", 0))
			return _tn("log.radar_reveal_one", "log.radar_reveal_many", cnt, {"count": cnt})
		"failure":
			var sid: String = str(entry.get("skill_id", ""))
			var cid: String = str(entry.get("challenge_id", ""))
			var sdef: Dictionary = gd.call("get_skill", sid) if gd != null else {}
			var cdef: Dictionary = gd.call("get_challenge", cid) if gd != null else {}
			var gender: String = str(entry.get("gender", "m"))
			var soldier_name: String = str(entry.get("soldier", ""))
			var line: String = _tg("log.tile_failed", gender, {
				"soldier": soldier_name,
				"skill": _data_str("skill", sid, "name", str(sdef.get("name", sid))),
				"challenge": _data_str("challenge", cid, "name", str(cdef.get("name", cid))),
				"roll": int(entry.get("roll", 0)),
				"chance": int(entry.get("chance", 0)),
				"damage": int(entry.get("damage", 1)),
				"hp": int(entry.get("hp", 0)),
				"bonus": int(entry.get("bonus", 10)),
			})
			if bool(entry.get("ko", false)):
				line += " " + _tg("log.soldier_ko", gender, {"soldier": soldier_name})
			return line
		"victory":
			var cnt: int = int(entry.get("count", 0))
			return _tn("log.victory_one", "log.victory_many", cnt, {
				"xp": int(entry.get("xp", 0)),
				"credits": int(entry.get("credits", 0)),
				"count": cnt,
			})
		"retreat":
			var cnt: int = int(entry.get("count", 0))
			return _tn("log.retreat_one", "log.retreat_many", cnt, {
				"xp": int(entry.get("xp", 0)),
				"count": cnt,
			})
		"squad_ko":
			return _t("log.squad_ko")
		"objective_locked":
			return _t("mission.objective_locked_relays", {"count": int(entry.get("count", 0))})
		"sub_objective_cleared":
			return _t("log.sub_objective_cleared", {"count": int(entry.get("count", 0))})
		"objective_unlocked":
			return _t("log.objective_unlocked")
		_:
			return ""


func _clear_children(container: Node) -> void:
	while container.get_child_count() > 0:
		var child: Node = container.get_child(0)
		container.remove_child(child)
		child.queue_free()


func _make_flat_box(bg_color: Color, border_color: Color, border_width: int, corner_radius: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg_color
	box.border_color = border_color
	box.border_width_left = border_width
	box.border_width_top = border_width
	box.border_width_right = border_width
	box.border_width_bottom = border_width
	box.corner_radius_top_left = corner_radius
	box.corner_radius_top_right = corner_radius
	box.corner_radius_bottom_left = corner_radius
	box.corner_radius_bottom_right = corner_radius
	return box


func _t(key: String, params: Dictionary = {}, context: String = "") -> String:
	var loc: Node = _get_loc()
	if loc != null and loc.has_method("t"):
		return str(loc.call("t", key, params, context))
	return key


func _tn(singular_key: String, plural_key: String, count: int, params: Dictionary = {}, context: String = "") -> String:
	var loc: Node = _get_loc()
	if loc != null and loc.has_method("tn"):
		return str(loc.call("tn", singular_key, plural_key, count, params, context))
	return singular_key if count == 1 else plural_key


func _tg(key: String, gender: String, params: Dictionary = {}, context: String = "") -> String:
	var loc: Node = _get_loc()
	if loc != null and loc.has_method("tg"):
		return str(loc.call("tg", key, gender, params, context))
	return key


func _data_str(domain: String, record_id: String, field: String, fallback: String) -> String:
	var loc: Node = _get_loc()
	if loc != null and loc.has_method("data_str"):
		return str(loc.call("data_str", domain, record_id, field, fallback))
	return fallback


func _get_tooltip_manager() -> Node:
	var loop: MainLoop = Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root.get_node_or_null("TooltipManager")
	return null


func _get_audio_manager() -> Node:
	var loop: MainLoop = Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root.get_node_or_null("AudioManager")
	return null


func _get_game_data() -> Node:
	var loop: MainLoop = Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root.get_node_or_null("GameData")
	return null


func _get_loc() -> Node:
	var loop: MainLoop = Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root.get_node_or_null("Loc")
	return null


func _play_sfx(cue_id: String) -> void:
	var am: Node = _get_audio_manager()
	if am != null and am.has_method("play_sfx"):
		am.call("play_sfx", cue_id)


func _play_skill_sfx(skill: Dictionary) -> void:
	var am: Node = _get_audio_manager()
	if am != null and am.has_method("play_skill_sfx"):
		am.call("play_skill_sfx", skill)
