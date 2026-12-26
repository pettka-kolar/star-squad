# res://scripts/geoscape/geoscape_screen.gd
# Real-time Geoscape Globe Screen Controller (GDD v1.1 Sections 3, 5, 6, 7, 8).
# Drives GeoscapeSim, renders EarthMap, opens InterceptionModal, and dispatches Transports.
class_name GeoscapeScreen
extends Control

signal launch_tactical_mission_requested(site_id: String, squad_ids: Array[String])
signal open_management_screen_requested(screen_id: String, base_id: String)
signal veteran_new_run_requested
signal autosave_requested
signal run_ended_triggered(event: Dictionary)
signal help_requested
signal options_requested
signal tutorial_trigger_requested(step_id: String)

const HOURS_PER_SEC_AT_1X: float = 1.0

const COLOR_CARD_BG := Color(0.102, 0.184, 0.294)
const COLOR_ACCENT_CYAN := Color(0.000, 0.831, 1.000)
const COLOR_ACCENT_GOLD := Color(1.000, 0.820, 0.400)
const COLOR_ACCENT_GREEN := Color(0.478, 0.898, 0.510)
const COLOR_ACCENT_RED := Color(0.902, 0.224, 0.275)

var _state: RunState
var _sim: GeoscapeSim
var _speed: GeoscapeSim.Speed = GeoscapeSim.Speed.PAUSED
var _ui_initialized: bool = false

var _selected_kind: String = "base" # base | ufo | site
var _selected_id: String = "base_hq"
var _base_placement_mode: bool = false
var _selected_squad_ids: Array[String] = []
var _squad_initialized_for_site_id: String = ""
var _log_entries: Array[Dictionary] = []

var _title_label: Label
var _clock_label: Label
var _pause_button: Button
var _speed1_button: Button
var _speed2_button: Button
var _speed4_button: Button
var _alien_control_label: Label
var _alien_control_bar: ProgressBar
var _exhaustion_badge: Label
var _trust_badge: Label
var _ops_status_label: Label
var _dock_buttons: Dictionary = {}
var _mute_button: Button
var _help_button: Button
var _options_button: Button
var _resources_hbox: HBoxContainer
var _funding_label: Label
var _crisis_badge: Label
var _veteran_restart_button: Button
var _alert_banner: PanelContainer
var _alert_label: Label
var _alert_cancel_button: Button
var _alert_veteran_button: Button
var _earth_map: EarthMap
var _log_header: Label
var _event_log: RichTextLabel
var _inspector_vbox: VBoxContainer
var _ufo_dispatch_modal: UfoDispatchModal
var _interception_modal: InterceptionModal
var _saved_speed_for_dispatch: GeoscapeSim.Speed = GeoscapeSim.Speed.PAUSED
var _paused_for_dispatch: bool = false


func _ready() -> void:
	_ensure_ui_initialized()
	if _state != null:
		refresh_all()


func _ensure_ui_initialized() -> void:
	if _ui_initialized:
		return
	_title_label = $OuterMargin/RootVBox/TopBar/TopMargin/TopVBox/TopRow1/TitleLabel
	_clock_label = $OuterMargin/RootVBox/TopBar/TopMargin/TopVBox/TopRow1/ClockLabel
	_pause_button = $OuterMargin/RootVBox/TopBar/TopMargin/TopVBox/TopRow1/SpeedHBox/PauseButton
	_speed1_button = $OuterMargin/RootVBox/TopBar/TopMargin/TopVBox/TopRow1/SpeedHBox/Speed1Button
	_speed2_button = $OuterMargin/RootVBox/TopBar/TopMargin/TopVBox/TopRow1/SpeedHBox/Speed2Button
	_speed4_button = $OuterMargin/RootVBox/TopBar/TopMargin/TopVBox/TopRow1/SpeedHBox/Speed4Button
	_alien_control_label = $OuterMargin/RootVBox/TopBar/TopMargin/TopVBox/TopRow1/MetersHBox/AlienControlLabel
	_alien_control_bar = $OuterMargin/RootVBox/TopBar/TopMargin/TopVBox/TopRow1/MetersHBox/AlienControlBar
	_exhaustion_badge = $OuterMargin/RootVBox/TopBar/TopMargin/TopVBox/TopRow1/MetersHBox/ExhaustionBadge
	_trust_badge = $OuterMargin/RootVBox/TopBar/TopMargin/TopVBox/TopRow1/MetersHBox/TrustBadge
	_ops_status_label = $OuterMargin/RootVBox/TopBar/TopMargin/TopVBox/TopRow1/OpsStatusLabel
	var dock_hbox: HBoxContainer = $OuterMargin/RootVBox/TopBar/TopMargin/TopVBox/CommandDockHBox
	_dock_buttons = {
		"soldiers": dock_hbox.get_node("DockSoldiersButton") as Button,
		"interceptors": dock_hbox.get_node("DockInterceptorsButton") as Button,
		"manufacturing": dock_hbox.get_node("DockManufacturingButton") as Button,
		"research": dock_hbox.get_node("DockResearchButton") as Button,
		"buildings": dock_hbox.get_node("DockBuildingsButton") as Button,
		"encyclopedia": dock_hbox.get_node("DockEncyclopediaButton") as Button,
	}
	_mute_button = $OuterMargin/RootVBox/TopBar/TopMargin/TopVBox/TopRow1/MuteButton
	_help_button = $OuterMargin/RootVBox/TopBar/TopMargin/TopVBox/TopRow1/HelpButton
	_options_button = $OuterMargin/RootVBox/TopBar/TopMargin/TopVBox/TopRow1/OptionsButton
	_resources_hbox = $OuterMargin/RootVBox/TopBar/TopMargin/TopVBox/TopRow2/ResourcesHBox
	_funding_label = $OuterMargin/RootVBox/TopBar/TopMargin/TopVBox/TopRow2/FundingLabel
	_crisis_badge = $OuterMargin/RootVBox/TopBar/TopMargin/TopVBox/TopRow2/CrisisBadge
	_veteran_restart_button = $OuterMargin/RootVBox/TopBar/TopMargin/TopVBox/TopRow2/VeteranRestartButton
	_alert_banner = $OuterMargin/RootVBox/AlertBanner
	_alert_label = $OuterMargin/RootVBox/AlertBanner/AlertMargin/AlertHBox/AlertLabel
	_alert_cancel_button = $OuterMargin/RootVBox/AlertBanner/AlertMargin/AlertHBox/AlertCancelButton
	_alert_veteran_button = $OuterMargin/RootVBox/AlertBanner/AlertMargin/AlertHBox/AlertVeteranButton
	_earth_map = $OuterMargin/RootVBox/MainHBox/CenterVBox/MapPanel/MapMargin/EarthMap
	_log_header = $OuterMargin/RootVBox/MainHBox/CenterVBox/LogPanel/LogMargin/LogVBox/LogHeader
	_event_log = $OuterMargin/RootVBox/MainHBox/CenterVBox/LogPanel/LogMargin/LogVBox/EventLog
	_inspector_vbox = $OuterMargin/RootVBox/MainHBox/RightPanel/RightMargin/RightScroll/InspectorVBox
	_ufo_dispatch_modal = $UfoDispatchModal
	_interception_modal = $InterceptionModal

	_pause_button.pressed.connect(set_speed.bind(GeoscapeSim.Speed.PAUSED))
	_speed1_button.pressed.connect(set_speed.bind(GeoscapeSim.Speed.NORMAL))
	_speed2_button.pressed.connect(set_speed.bind(GeoscapeSim.Speed.FAST))
	_speed4_button.pressed.connect(set_speed.bind(GeoscapeSim.Speed.ULTRA))
	for sid: String in _dock_buttons:
		var dbtn: Button = _dock_buttons[sid] as Button
		if dbtn != null:
			dbtn.pressed.connect(func() -> void:
				_play_sfx("ui_click")
				open_management_screen_requested.emit(sid, _selected_id if _selected_kind == "base" else "base_hq")
			)
	_mute_button.pressed.connect(_on_mute_pressed)
	_help_button.pressed.connect(func() -> void:
		_play_sfx("ui_click")
		help_requested.emit()
	)
	_options_button.pressed.connect(func() -> void:
		_play_sfx("ui_click")
		options_requested.emit()
	)
	_veteran_restart_button.pressed.connect(_on_veteran_restart_pressed)
	_alert_veteran_button.pressed.connect(_on_veteran_restart_pressed)
	_alert_cancel_button.pressed.connect(_on_cancel_base_placement)

	_earth_map.base_selected.connect(_on_base_selected)
	_earth_map.ufo_selected.connect(_on_ufo_selected)
	_earth_map.mission_site_selected.connect(_on_site_selected)
	_earth_map.continent_clicked_for_base.connect(_on_continent_clicked_for_base)

	_ufo_dispatch_modal.launch_confirmed.connect(_on_dispatch_launch_confirmed)
	_ufo_dispatch_modal.cancelled.connect(_on_dispatch_cancelled)
	_interception_modal.interception_finished.connect(_on_interception_finished)
	_interception_modal.break_off_requested.connect(_on_interception_break_off)

	var loc: Node = _get_loc()
	if loc != null and loc.has_signal("locale_changed") and not loc.is_connected("locale_changed", _on_locale_changed):
		loc.connect("locale_changed", _on_locale_changed)
	var am: Node = _get_audio_manager()
	if am != null and am.has_signal("settings_changed") and not am.is_connected("settings_changed", _on_audio_settings_changed):
		am.connect("settings_changed", _on_audio_settings_changed)

	_bind_static_tooltips()
	_ui_initialized = true


func _exit_tree() -> void:
	var loc: Node = _get_loc()
	if loc != null and loc.has_signal("locale_changed") and loc.is_connected("locale_changed", _on_locale_changed):
		loc.disconnect("locale_changed", _on_locale_changed)
	var am: Node = _get_audio_manager()
	if am != null and am.has_signal("settings_changed") and am.is_connected("settings_changed", _on_audio_settings_changed):
		am.disconnect("settings_changed", _on_audio_settings_changed)


func setup_geoscape(run_state: RunState, sim: GeoscapeSim) -> void:
	_state = run_state
	_sim = sim
	_selected_kind = "base"
	_selected_id = "base_hq"
	_base_placement_mode = false
	_selected_squad_ids.clear()
	_squad_initialized_for_site_id = ""
	_log_entries.clear()
	_ensure_ui_initialized()
	_earth_map.set_run_state(_state)
	_earth_map.set_base_placement_mode(false)
	_earth_map.set_selection(_selected_kind, _selected_id)
	_event_log.clear()
	set_speed(GeoscapeSim.Speed.PAUSED)
	refresh_all()


func set_speed(new_speed: GeoscapeSim.Speed) -> void:
	_speed = new_speed
	_ensure_ui_initialized()
	_refresh_speed_buttons()


func get_dock_button(screen_id: String) -> Button:
	_ensure_ui_initialized()
	if screen_id == "options":
		return _options_button
	return _dock_buttons.get(screen_id, null) as Button


func enter_base_placement_mode() -> void:
	_ensure_ui_initialized()
	_base_placement_mode = true
	if _earth_map != null:
		_earth_map.set_base_placement_mode(true)
	_refresh_alert_banner()


func get_speed() -> GeoscapeSim.Speed:
	return _speed


func get_tutorial_spotlight(target_id: String) -> Control:
	_ensure_ui_initialized()
	match target_id:
		"speed_bar":
			return $OuterMargin/RootVBox/TopBar/TopMargin/TopVBox/TopRow1/SpeedHBox
		"command_dock":
			return $OuterMargin/RootVBox/TopBar/TopMargin/TopVBox/CommandDockHBox
		"earth_map":
			return _earth_map
		"inspector":
			return $OuterMargin/RootVBox/MainHBox/RightPanel
		_:
			return null


func get_hud_title_text() -> String:
	return _title_label.text if _title_label != null else ""


func push_log_event(entry: Dictionary) -> void:
	_ensure_ui_initialized()
	_log_entries.append(entry)
	_event_log.append_text(_render_log_entry(entry) + "\n")


func refresh_all() -> void:
	_ensure_ui_initialized()
	if _state == null or _sim == null:
		return
	_refresh_hud()
	_refresh_alert_banner()
	_refresh_inspector()
	_earth_map.set_selection(_selected_kind, _selected_id)
	_earth_map.queue_redraw()


func has_open_modal() -> bool:
	return (_interception_modal != null and _interception_modal.visible) or (_ufo_dispatch_modal != null and _ufo_dispatch_modal.visible)


func _unhandled_input(event: InputEvent) -> void:
	if not visible or has_open_modal():
		return
	if event is InputEventKey:
		var ek: InputEventKey = event as InputEventKey
		if ek.pressed and not ek.echo and ek.keycode == KEY_SPACE:
			if _speed == GeoscapeSim.Speed.PAUSED:
				set_speed(GeoscapeSim.Speed.NORMAL)
			else:
				set_speed(GeoscapeSim.Speed.PAUSED)
			get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not visible or _state == null or _sim == null:
		return
	if has_open_modal():
		return
	if _speed == GeoscapeSim.Speed.PAUSED or _state.run_status != "active":
		return

	var delta_hours: float = delta * float(_speed) * HOURS_PER_SEC_AT_1X
	var events: Array[Dictionary] = _sim.advance_hours(delta_hours)
	if not events.is_empty():
		_handle_sim_events(events)
	_refresh_hud()
	_refresh_alert_banner()
	if not events.is_empty():
		_refresh_inspector()


func _handle_sim_events(events: Array[Dictionary]) -> void:
	for ev: Dictionary in events:
		push_log_event(ev)
		if bool(ev.get("auto_pause", false)):
			set_speed(GeoscapeSim.Speed.PAUSED)

		var ev_type: String = str(ev.get("type", ""))
		if ev_type == "ufo_detected":
			_selected_kind = "ufo"
			_selected_id = str(ev.get("ufo_id", ""))
			_play_sfx("ufo_detected")
			tutorial_trigger_requested.emit("geo_interception")
		elif ev_type == "site_spawned":
			_selected_kind = "site"
			_selected_id = str(ev.get("site_id", ""))
			tutorial_trigger_requested.emit("geo_deploy_squad")
		elif ev_type == "interception_ready":
			var fighter: Dictionary = _state.get_fighter(str(ev.get("fighter_id", "")))
			var pilot: Dictionary = _state.get_pilot(str(ev.get("pilot_id", "")))
			var ufo: Dictionary = _state.get_ufo(str(ev.get("ufo_id", "")))
			if not fighter.is_empty() and not pilot.is_empty() and not ufo.is_empty():
				if not _interception_modal.visible:
					_interception_modal.open_interception(_sim, fighter, pilot, ufo)
				tutorial_trigger_requested.emit("geo_interception")
		elif ev_type == "mission_ready":
			var site_id: String = str(ev.get("site_id", ""))
			var sq: Array[String] = []
			for raw_sid: Variant in ev.get("squad_ids", []):
				sq.append(str(raw_sid))
			launch_tactical_mission_requested.emit(site_id, sq)
		elif ev_type == "research_completed":
			_play_sfx("research_breakthrough")
			autosave_requested.emit()
		elif ev_type == "run_ended":
			set_speed(GeoscapeSim.Speed.PAUSED)
			run_ended_triggered.emit(ev)


# ------------------------------------------------------------------------------
# Language Selector
# ------------------------------------------------------------------------------

func _on_locale_changed(_locale_code: String) -> void:
	refresh_all()
	_rerender_log()


func _on_audio_settings_changed(_settings: Dictionary) -> void:
	_refresh_mute_button()


func _on_mute_pressed() -> void:
	var am: Node = _get_audio_manager()
	if am == null:
		return
	var cur: bool = bool((am.call("get_settings") as Dictionary).get("muted", false))
	am.call("set_muted", not cur)
	if cur:
		_play_sfx("ui_click")


func _refresh_mute_button() -> void:
	if _mute_button == null:
		return
	var am: Node = _get_audio_manager()
	var is_muted: bool = false
	if am != null and am.has_method("get_settings"):
		is_muted = bool((am.call("get_settings") as Dictionary).get("muted", false))
	_mute_button.text = _t("audio.muted_short") if is_muted else _t("audio.sound_short")
	_mute_button.tooltip_text = _t("audio.muted") if is_muted else _t("audio.sound_on")


func _bind_static_tooltips() -> void:
	var tm: Node = _get_tooltip_manager()
	if tm == null or not tm.has_method("bind_control"):
		return
	for ctrl: Control in [_alien_control_label, _alien_control_bar]:
		if ctrl != null:
			tm.call("bind_control", ctrl, _build_alien_control_tooltip)


func _build_alien_control_tooltip() -> Dictionary:
	if _state == null or _sim == null:
		return {}
	var br: Dictionary = _sim.calculate_projected_funding_breakdown()
	var ac: int = _state.alien_control
	var factor: float = clampf(1.0 - (float(ac) / 120.0), 0.10, 1.0)
	var penalty_pct: int = roundi((1.0 - factor) * 100.0)
	return {
		"title": _t("term.mechanic.alien_control", {}, "mechanic"),
		"summary": _t("tooltip.alien_control.summary", {"pct": ac, "penalty": penalty_pct}),
		"details": _t("tooltip.alien_control.details", {
			"pct": ac,
			"factor": "%.2f" % factor,
			"gross": int(br.get("gross_income", 0)),
			"upkeep": int(br.get("upkeep", 0)),
			"net": int(br.get("net", 0)),
		}),
		"accent_color": COLOR_ACCENT_RED if ac >= 70 else (COLOR_ACCENT_GOLD if ac >= 40 else COLOR_ACCENT_GREEN),
	}


func _build_resource_tooltip(res_id: String) -> Dictionary:
	var amount: int = _state.credits if res_id == "credits" else int(_state.resources.get(res_id, 0))
	return {
		"title": _t("term.resource." + res_id, {}, "resource"),
		"summary": _t("tooltip.resource.summary", {"amount": amount}),
		"details": _t("tooltip.resource.details." + res_id),
		"accent_color": COLOR_ACCENT_GOLD if res_id == "credits" else COLOR_ACCENT_CYAN,
	}


# ------------------------------------------------------------------------------
# Top HUD & Crisis Forecast
# ------------------------------------------------------------------------------

func _refresh_hud() -> void:
	_title_label.text = _t("geoscape.title")
	_log_header.text = _t("geoscape.header.log")
	_pause_button.text = _t("geoscape.speed.pause")
	_speed1_button.text = _t("geoscape.speed.1x")
	_speed2_button.text = _t("geoscape.speed.2x")
	_speed4_button.text = _t("geoscape.speed.4x")

	var total_hours: int = int(floor(_state.game_hours))
	var day: int = int(floor(_state.game_hours / 24.0)) + 1
	var hour: int = total_hours % 24
	_clock_label.text = _t("geoscape.clock", {"day": day, "hour": "%02d" % hour})

	_alien_control_label.text = _t("geoscape.hud.alien_control", {"pct": _state.alien_control})
	_alien_control_bar.min_value = 0.0
	_alien_control_bar.max_value = 100.0
	_alien_control_bar.value = float(_state.alien_control)
	var ac_col: Color = COLOR_ACCENT_GREEN
	if _state.alien_control >= 70:
		ac_col = COLOR_ACCENT_RED
	elif _state.alien_control >= 40:
		ac_col = COLOR_ACCENT_GOLD
	_alien_control_bar.add_theme_stylebox_override("fill", _make_box(ac_col, ac_col.lightened(0.2), 0, 4))
	_alien_control_bar.add_theme_stylebox_override("background", _make_box(Color(0.05, 0.10, 0.18), Color(0.24, 0.36, 0.52), 1, 4))

	var tm: Node = _get_tooltip_manager()
	var rev_exh: bool = bool(_state.revealed_meters.get("alien_exhaustion", false))
	_exhaustion_badge.visible = rev_exh
	if rev_exh:
		var exh_pct: int = _state.get_exhaustion_pct(GameData)
		var exh_tgt: int = _state.get_exhaustion_target(GameData)
		_exhaustion_badge.text = _t("geoscape.hud.exhaustion", {"pct": exh_pct})
		_exhaustion_badge.mouse_filter = Control.MOUSE_FILTER_PASS
		if tm != null and tm.has_method("bind_control"):
			tm.call("bind_control", _exhaustion_badge, func() -> Dictionary:
				return {
					"title": _t("term.mechanic.war_exhaustion", {}, "mechanic"),
					"summary": _t("geoscape.hud.exhaustion", {"pct": _state.get_exhaustion_pct(GameData)}),
					"details": _t("tooltip.victory_meter.raw", {"raw": _state.alien_war_exhaustion, "target": exh_tgt}),
					"accent_color": COLOR_ACCENT_GREEN,
				}
			)

	var rev_trust: bool = bool(_state.revealed_meters.get("diplomatic_trust", false))
	_trust_badge.visible = rev_trust
	if rev_trust:
		var tr_pct: int = _state.get_diplomatic_trust_pct(GameData)
		var tr_tgt: int = _state.get_diplomatic_trust_target(GameData)
		_trust_badge.text = _t("geoscape.hud.trust", {"pct": tr_pct})
		_trust_badge.mouse_filter = Control.MOUSE_FILTER_PASS
		if tm != null and tm.has_method("bind_control"):
			tm.call("bind_control", _trust_badge, func() -> Dictionary:
				return {
					"title": _t("term.mechanic.diplomatic_trust", {}, "mechanic"),
					"summary": _t("geoscape.hud.trust", {"pct": _state.get_diplomatic_trust_pct(GameData)}),
					"details": _t("tooltip.victory_meter.raw", {"raw": _state.diplomatic_trust, "target": tr_tgt}),
					"accent_color": Color(0.608, 0.365, 0.898),
				}
			)

	_refresh_command_dock()
	_options_button.text = _t("hud.button.options")
	_refresh_mute_button()
	_help_button.tooltip_text = _t("tutorial.button.help_tooltip")
	_ops_status_label.text = _t("geoscape.hud.ops_status", {
		"lab": _state.active_research.size(),
		"workshop": _state.manufacturing_queue.size(),
	})

	# Credits + key resources with AssetLibrary icons
	_clear_children(_resources_hbox)
	_add_resource_chip("credits", _state.credits)
	for res_id: String in ["steelite", "volt_cells", "titan_alloy", "xeno_shell", "plasma_core", "star_crystal"]:
		_add_resource_chip(res_id, int(_state.resources.get(res_id, 0)))

	var f_net: int = _sim.calculate_projected_funding_net()
	var hrs_left: int = maxi(0, int(ceil(_state.funding_cycle_interval_hours - _state.funding_cycle_hours)))
	var sign_str: String = "+" if f_net >= 0 else ""
	_funding_label.text = _tn("geoscape.hud.funding_one", "geoscape.hud.funding_many", hrs_left, {
		"net": "%s%d" % [sign_str, f_net],
		"count": hrs_left,
	})

	var forecast: Dictionary = _sim.evaluate_crisis_forecast()
	var level: String = str(forecast.get("level", "none"))
	_crisis_badge.visible = (level != "none")
	_veteran_restart_button.visible = bool(forecast.get("show_veteran_restart", false)) or _state.run_status != "active"
	_veteran_restart_button.text = _t("geoscape.button.veteran_restart")
	if level == "yellow":
		_crisis_badge.text = _t("geoscape.crisis.badge_yellow")
		_crisis_badge.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
	elif level == "red":
		_crisis_badge.text = _t("geoscape.crisis.badge_red")
		_crisis_badge.add_theme_color_override("font_color", COLOR_ACCENT_RED)


func _refresh_command_dock() -> void:
	if _state == null or _sim == null:
		return
	var t_call := Callable(self, "_t")
	for sid: String in _dock_buttons:
		var btn: Button = _dock_buttons[sid] as Button
		if btn == null:
			continue
		btn.text = ManagementNavBar.get_nav_button_label(_state, sid, t_call)
		ManagementNavBar.apply_nav_button_style(btn, false)


func _refresh_speed_buttons() -> void:
	var buttons: Array[Array] = [
		[_pause_button, GeoscapeSim.Speed.PAUSED],
		[_speed1_button, GeoscapeSim.Speed.NORMAL],
		[_speed2_button, GeoscapeSim.Speed.FAST],
		[_speed4_button, GeoscapeSim.Speed.ULTRA],
	]
	for pair: Array in buttons:
		var btn: Button = pair[0] as Button
		var spd: GeoscapeSim.Speed = pair[1] as GeoscapeSim.Speed
		var active: bool = (_speed == spd)
		var bg: Color = Color(0.16, 0.44, 0.66) if active else COLOR_CARD_BG
		var bd: Color = COLOR_ACCENT_GOLD if active else Color(0.0, 0.831, 1.0, 0.45)
		btn.add_theme_stylebox_override("normal", ManagementNavBar.make_nav_button_box(bg, bd, 2, 6, 8.0, 4.0))
		btn.add_theme_stylebox_override("hover", ManagementNavBar.make_nav_button_box(bg.lightened(0.08), COLOR_ACCENT_CYAN, 2, 6, 8.0, 4.0))
		btn.add_theme_stylebox_override("pressed", ManagementNavBar.make_nav_button_box(Color(0.12, 0.34, 0.54), COLOR_ACCENT_GOLD, 2, 6, 8.0, 4.0))
		btn.add_theme_stylebox_override("focus", ManagementNavBar.make_nav_button_box(bg, COLOR_ACCENT_CYAN, 2, 6, 8.0, 4.0, false))


func _refresh_alert_banner() -> void:
	_alert_cancel_button.visible = false
	_alert_veteran_button.visible = false
	_alert_cancel_button.text = _t("geoscape.button.cancel")
	_alert_veteran_button.text = _t("geoscape.button.veteran_restart")

	if _state.run_status != "active":
		_alert_banner.visible = true
		_alert_label.text = _t("geoscape.run_end." + _state.run_status)
		_alert_label.add_theme_color_override("font_color", COLOR_ACCENT_GREEN if _state.run_status.begins_with("victory") else COLOR_ACCENT_RED)
		_alert_veteran_button.visible = true
		return

	if _base_placement_mode:
		_alert_banner.visible = true
		_alert_label.text = _t("geoscape.banner.place_base", {
			"credits": RunState.NEW_BASE_CREDITS_COST,
			"steelite": RunState.NEW_BASE_STEELITE_COST,
		})
		_alert_label.add_theme_color_override("font_color", COLOR_ACCENT_CYAN)
		_alert_cancel_button.visible = true
		return

	var forecast: Dictionary = _sim.evaluate_crisis_forecast()
	var level: String = str(forecast.get("level", "none"))
	if level == "red":
		_alert_banner.visible = true
		var reasons: Array = forecast.get("reasons", []) as Array
		var r_key: String = str(reasons[0]) if not reasons.is_empty() else "geoscape.crisis.red_control_no_fighters"
		_alert_label.text = _t(r_key)
		_alert_label.add_theme_color_override("font_color", COLOR_ACCENT_RED)
		_alert_veteran_button.visible = true
	elif level == "yellow":
		_alert_banner.visible = true
		var reasons: Array = forecast.get("reasons", []) as Array
		var r_key: String = str(reasons[0]) if not reasons.is_empty() else "geoscape.crisis.yellow_control"
		_alert_label.text = _t(r_key)
		_alert_label.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
	else:
		_alert_banner.visible = false


func _add_resource_chip(res_id: String, amount: int) -> void:
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 4)
	var tex: Texture2D = AssetLibrary.get_resource_icon(res_id)
	if tex != null:
		var icon := TextureRect.new()
		icon.custom_minimum_size = Vector2(18, 18)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.texture = tex
		hbox.add_child(icon)
	var lbl := Label.new()
	lbl.text = str(amount)
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", COLOR_ACCENT_GOLD if res_id == "credits" else Color(0.92, 0.96, 1.0))
	hbox.add_child(lbl)
	hbox.mouse_filter = Control.MOUSE_FILTER_PASS
	var tm: Node = _get_tooltip_manager()
	if tm != null and tm.has_method("bind_control"):
		tm.call("bind_control", hbox, _build_resource_tooltip.bind(res_id))
	_resources_hbox.add_child(hbox)


# ------------------------------------------------------------------------------
# Context-Sensitive Right Inspector
# ------------------------------------------------------------------------------

func _refresh_inspector() -> void:
	_clear_children(_inspector_vbox)

	# Keep selection valid
	if _selected_kind == "ufo" and _state.get_ufo(_selected_id).is_empty():
		_selected_kind = "base"
		_selected_id = "base_hq"
	elif _selected_kind == "site" and _state.get_mission_site(_selected_id).is_empty():
		_selected_kind = "base"
		_selected_id = "base_hq"

	match _selected_kind:
		"ufo":
			_build_ufo_inspector(_state.get_ufo(_selected_id))
		"site":
			_build_site_inspector(_state.get_mission_site(_selected_id))
		_:
			var base: Dictionary = _state.get_base(_selected_id)
			if base.is_empty() and not _state.bases.is_empty():
				base = _state.bases[0]
				_selected_id = str(base["id"])
			_build_base_inspector(base)

	# Always expose Spawn Test UFO + Build New Base convenience actions at bottom
	var sep := HSeparator.new()
	_inspector_vbox.add_child(sep)

	var new_base_btn := Button.new()
	new_base_btn.text = _t("geoscape.button.build_new_base", {
		"credits": RunState.NEW_BASE_CREDITS_COST,
		"steelite": RunState.NEW_BASE_STEELITE_COST,
	})
	new_base_btn.disabled = (_state.credits < RunState.NEW_BASE_CREDITS_COST or int(_state.resources.get("steelite", 0)) < RunState.NEW_BASE_STEELITE_COST)
	new_base_btn.pressed.connect(_on_toggle_base_placement)
	_inspector_vbox.add_child(new_base_btn)

	var spawn_btn := Button.new()
	spawn_btn.text = _t("geoscape.button.spawn_test_ufo")
	spawn_btn.pressed.connect(_on_spawn_test_ufo_pressed)
	_inspector_vbox.add_child(spawn_btn)


func _build_base_inspector(base: Dictionary) -> void:
	if base.is_empty():
		return
	var base_id: String = str(base["id"])
	var cont_id: String = str(base.get("continent_id", "europe"))

	var title := Label.new()
	title.text = _get_base_display_name(base)
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", COLOR_ACCENT_CYAN)
	_inspector_vbox.add_child(title)

	var sub := Label.new()
	sub.text = _t("geoscape.continent." + cont_id, {}, "continent")
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", Color(0.78, 0.88, 0.98))
	_inspector_vbox.add_child(sub)

	# Facilities list + quick build buttons
	var fac_hdr := Label.new()
	fac_hdr.text = _t("geoscape.header.facilities")
	fac_hdr.add_theme_font_size_override("font_size", 12)
	fac_hdr.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
	_inspector_vbox.add_child(fac_hdr)

	var facs: Array = base.get("facilities", []) as Array
	var fac_names: Array[String] = []
	for raw_f: Variant in facs:
		fac_names.append(_t("geoscape.facility." + str(raw_f), {}, "facility"))
	var fac_lbl := Label.new()
	var fac_summary: String = ", ".join(fac_names)
	fac_lbl.text = fac_summary
	fac_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	fac_lbl.add_theme_font_size_override("font_size", 12)
	_inspector_vbox.add_child(fac_lbl)

	var queue: Array = base.get("facility_queue", []) as Array
	for raw_q: Variant in queue:
		var q: Dictionary = raw_q as Dictionary
		var hrs: int = maxi(1, int(ceil(float(q.get("hours_remaining", 0.0)))))
		var qlbl := Label.new()
		qlbl.text = _tn("geoscape.facility.building_one", "geoscape.facility.building_many", hrs, {
			"name": _t("geoscape.facility." + str(q.get("facility_id", "")), {}, "facility"),
			"count": hrs,
		})
		qlbl.add_theme_font_size_override("font_size", 11)
		qlbl.add_theme_color_override("font_color", COLOR_ACCENT_CYAN)
		_inspector_vbox.add_child(qlbl)

	for build_fid: String in ["radar_array", "pilot_hangar", "medbay"]:
		if facs.has(build_fid):
			continue
		var already_queued: bool = false
		for raw_q: Variant in queue:
			if str((raw_q as Dictionary).get("facility_id", "")) == build_fid:
				already_queued = true
				break
		if already_queued:
			continue
		var spec: Dictionary = RunState.FACILITY_SPECS[build_fid] as Dictionary
		var b_btn := Button.new()
		b_btn.text = _t("geoscape.button.build_facility", {
			"name": _t("geoscape.facility." + build_fid, {}, "facility"),
			"credits": int(spec.get("credits", 0)),
		})
		b_btn.disabled = (
			_state.credits < int(spec.get("credits", 0))
			or int(_state.resources.get("steelite", 0)) < int(spec.get("steelite", 0))
			or int(_state.resources.get("volt_cells", 0)) < int(spec.get("volt_cells", 0))
		)
		b_btn.pressed.connect(_on_build_facility_pressed.bind(base_id, build_fid))
		_inspector_vbox.add_child(b_btn)

	# Stationed Soldiers
	var s_hdr := Label.new()
	s_hdr.text = _t("geoscape.header.soldiers")
	s_hdr.add_theme_font_size_override("font_size", 12)
	s_hdr.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
	_inspector_vbox.add_child(s_hdr)

	for s: Dictionary in _state.soldiers:
		if str(s.get("base_id", "")) != base_id:
			continue
		var hp: int = int(s.get("hp", 0))
		var max_hp: int = int(s.get("max_hp", 10))
		var gender: String = str(s.get("gender", "m"))
		var status_key: String = "debrief.status.ready"
		if bool(s.get("knocked_out_for_run", false)) or hp <= 0:
			status_key = "debrief.status.knocked_out"
		elif hp < max_hp:
			status_key = "debrief.status.wounded"

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		var tex: Texture2D = AssetLibrary.get_role_portrait(str(s.get("role", "assault")))
		if tex != null:
			var img := TextureRect.new()
			img.custom_minimum_size = Vector2(28, 28)
			img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			img.texture = tex
			if hp <= 0:
				img.modulate = Color(0.45, 0.45, 0.50, 0.65)
			row.add_child(img)
		var lbl := Label.new()
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.add_theme_font_size_override("font_size", 11)
		lbl.text = _t("geoscape.roster.unit_line", {
			"name": str(s.get("name", "")),
			"hp": hp,
			"max_hp": max_hp,
			"status": _tg(status_key, gender, {}, "soldier_status"),
		})
		row.add_child(lbl)
		_inspector_vbox.add_child(row)

	# Stationed Pilots & Craft
	var p_hdr := Label.new()
	p_hdr.text = _t("geoscape.header.pilots_craft")
	p_hdr.add_theme_font_size_override("font_size", 12)
	p_hdr.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
	_inspector_vbox.add_child(p_hdr)

	for p: Dictionary in _state.pilots:
		if str(p.get("base_id", "")) != base_id:
			continue
		var ko: bool = bool(p.get("knocked_out_for_run", false))
		var p_status: String = _tg("geoscape.pilot.ko" if ko else "geoscape.pilot.ready", str(p.get("gender", "m")), {}, "pilot_status")
		var plbl := Label.new()
		plbl.add_theme_font_size_override("font_size", 11)
		plbl.text = _t("geoscape.roster.pilot_line", {
			"name": str(p.get("name", "")),
			"status": p_status,
			"xp": int(p.get("xp", 0)),
		})
		_inspector_vbox.add_child(plbl)

	for f: Dictionary in _state.fighters:
		if str(f.get("base_id", "")) != base_id:
			continue
		var flbl := Label.new()
		flbl.add_theme_font_size_override("font_size", 11)
		flbl.add_theme_color_override("font_color", COLOR_ACCENT_GREEN if str(f.get("status", "")) == "ready" else COLOR_ACCENT_GOLD)
		flbl.text = _t("geoscape.roster.fighter_line", {
			"name": _t(str(f.get("name_key", ""))) if not str(f.get("name_key", "")).is_empty() else str(f.get("name", "")),
			"hp": int(f.get("hp", 0)),
			"max_hp": int(f.get("max_hp", 10)),
			"status": _t("geoscape.craft_status." + str(f.get("status", "ready"))),
		})
		_inspector_vbox.add_child(flbl)


func _build_ufo_inspector(ufo: Dictionary) -> void:
	if ufo.is_empty():
		return
	var ufo_id: String = str(ufo["id"])
	var goal_id: String = str(ufo.get("goal", "scout"))

	var title := Label.new()
	title.text = _t("geoscape.ufo.title", {"goal": _t("geoscape.goal." + goal_id, {}, "ufo_goal")})
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
	_inspector_vbox.add_child(title)

	var desc := Label.new()
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size = Vector2(240, 0)
	desc.add_theme_font_size_override("font_size", 12)
	var ufo_type_id: String = str(ufo.get("ufo_type", "scout_saucer"))
	desc.text = _t("geoscape.ufo.details_typed", {
		"type": _t("geoscape.ufo_type." + ufo_type_id, {}, "ufo_type"),
		"tier": int(ufo.get("tier", 1)),
		"continent": _t("geoscape.continent." + str(ufo.get("continent_id", "europe")), {}, "continent"),
	})
	_inspector_vbox.add_child(desc)

	# Show interceptors already intercepting or engaged on this UFO
	for f: Dictionary in _state.fighters:
		if str(f.get("target_ufo_id", "")) == ufo_id and str(f.get("status", "")) in ["intercepting", "engaged"]:
			var fl := Label.new()
			fl.add_theme_font_size_override("font_size", 11)
			fl.add_theme_color_override("font_color", COLOR_ACCENT_CYAN)
			fl.text = _t("geoscape.ufo.assigned_fighter", {
				"fighter": str(f.get("name", f.get("id", ""))),
				"status": _t("geoscape.craft_status." + str(f.get("status", "intercepting"))),
			})
			_inspector_vbox.add_child(fl)

	var launch_btn := Button.new()
	launch_btn.text = _t("geoscape.button.intercept_ufo")
	launch_btn.pressed.connect(_on_open_ufo_dispatch.bind(ufo_id))
	_inspector_vbox.add_child(launch_btn)


func _build_site_inspector(site: Dictionary) -> void:
	if site.is_empty():
		return
	var site_id: String = str(site["id"])
	var m_type: String = str(site.get("mission_type", "landed_ufo"))
	var hrs: int = maxi(1, int(ceil(float(site.get("hours_remaining", 24.0)))))

	var title := Label.new()
	title.text = _t("geoscape.site_title." + m_type)
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", COLOR_ACCENT_CYAN)
	_inspector_vbox.add_child(title)

	var timer_lbl := Label.new()
	timer_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	timer_lbl.add_theme_font_size_override("font_size", 12)
	timer_lbl.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
	timer_lbl.text = _tn("geoscape.site.expires_one", "geoscape.site.expires_many", hrs, {
		"count": hrs,
		"penalty": int(site.get("expire_penalty", 4)),
	})
	_inspector_vbox.add_child(timer_lbl)

	# Auto-preselect up to 3 active soldiers once per site selection so manual unchecking persists
	var active_soldiers: Array[Dictionary] = _state.get_active_soldiers()
	if _squad_initialized_for_site_id != site_id:
		_squad_initialized_for_site_id = site_id
		_selected_squad_ids.clear()
		for i: int in range(mini(3, active_soldiers.size())):
			_selected_squad_ids.append(str(active_soldiers[i]["id"]))
	else:
		for j: int in range(_selected_squad_ids.size() - 1, -1, -1):
			var check_s: Dictionary = _state.get_soldier(_selected_squad_ids[j])
			if check_s.is_empty() or bool(check_s.get("knocked_out_for_run", false)) or int(check_s.get("hp", 0)) <= 0:
				_selected_squad_ids.remove_at(j)

	var pick_hdr := Label.new()
	pick_hdr.text = _t("geoscape.header.pick_squad")
	pick_hdr.add_theme_font_size_override("font_size", 12)
	pick_hdr.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
	_inspector_vbox.add_child(pick_hdr)

	for s: Dictionary in active_soldiers:
		var sid: String = str(s["id"])
		var cb := CheckBox.new()
		cb.text = _t("geoscape.roster.squad_pick", {
			"name": str(s.get("name", "")),
			"hp": int(s.get("hp", 0)),
			"max_hp": int(s.get("max_hp", 10)),
		})
		cb.button_pressed = _selected_squad_ids.has(sid)
		cb.toggled.connect(_on_squad_checkbox_toggled.bind(sid))
		_inspector_vbox.add_child(cb)

	var ready_transport: Dictionary = {}
	for transport: Dictionary in _state.transports:
		if str(transport.get("status", "")) == "ready":
			ready_transport = transport
			break

	var deploy_btn := Button.new()
	if ready_transport.is_empty():
		deploy_btn.text = _t("geoscape.button.transport_busy")
		deploy_btn.disabled = true
	else:
		deploy_btn.text = _tn("geoscape.button.launch_transport_one", "geoscape.button.launch_transport_many", _selected_squad_ids.size(), {
			"count": _selected_squad_ids.size(),
		})
		deploy_btn.disabled = _selected_squad_ids.is_empty() or _selected_squad_ids.size() > 3
		deploy_btn.pressed.connect(_on_launch_transport_pressed.bind(str(ready_transport["id"]), site_id))
	_inspector_vbox.add_child(deploy_btn)


# ------------------------------------------------------------------------------
# User Interaction Callbacks
# ------------------------------------------------------------------------------

func _on_base_selected(base_id: String) -> void:
	_selected_kind = "base"
	_selected_id = base_id
	refresh_all()


func _on_ufo_selected(ufo_id: String) -> void:
	_selected_kind = "ufo"
	_selected_id = ufo_id
	refresh_all()


func _on_site_selected(site_id: String) -> void:
	_selected_kind = "site"
	_selected_id = site_id
	refresh_all()


func _on_toggle_base_placement() -> void:
	_base_placement_mode = not _base_placement_mode
	_earth_map.set_base_placement_mode(_base_placement_mode)
	_refresh_alert_banner()


func _on_cancel_base_placement() -> void:
	_play_sfx("ui_cancel")
	_base_placement_mode = false
	_earth_map.set_base_placement_mode(false)
	_refresh_alert_banner()


func _on_continent_clicked_for_base(continent_id: String, norm_pos: Vector2) -> void:
	var res: Dictionary = _state.build_new_base(continent_id, norm_pos)
	_base_placement_mode = false
	_earth_map.set_base_placement_mode(false)
	if bool(res.get("ok", false)):
		var new_base: Dictionary = res["base"] as Dictionary
		_selected_kind = "base"
		_selected_id = str(new_base["id"])
		push_log_event({"type": "base_built", "continent_id": continent_id})
	else:
		push_log_event({"type": "error", "reason_key": str(res.get("reason_key", "geoscape.error.invalid_continent"))})
	refresh_all()


func _on_build_facility_pressed(base_id: String, facility_id: String) -> void:
	var res: Dictionary = _state.start_facility_construction(base_id, facility_id)
	if bool(res.get("ok", false)):
		push_log_event({"type": "facility_started", "facility_id": facility_id})
	else:
		push_log_event({"type": "error", "reason_key": str(res.get("reason_key", "geoscape.error.invalid_facility"))})
	refresh_all()


func _on_spawn_test_ufo_pressed() -> void:
	var ufo: Dictionary = _sim.spawn_test_ufo_in_radar()
	_selected_kind = "ufo"
	_selected_id = str(ufo["id"])
	push_log_event({"type": "ufo_detected", "ufo_id": str(ufo["id"]), "goal": str(ufo["goal"]), "continent_id": str(ufo["continent_id"])})
	refresh_all()


func _on_open_ufo_dispatch(ufo_id: String) -> void:
	if _ufo_dispatch_modal == null or _sim == null:
		return
	_play_sfx("ui_click")
	if not _paused_for_dispatch:
		_saved_speed_for_dispatch = _speed
		_paused_for_dispatch = true
		set_speed(GeoscapeSim.Speed.PAUSED)
	_ufo_dispatch_modal.open_dispatch(_sim, ufo_id)


func _on_dispatch_launch_confirmed(ufo_id: String, fighter_ids: Array[String]) -> void:
	_paused_for_dispatch = false
	var res: Dictionary = _sim.dispatch_interceptors(ufo_id, fighter_ids)
	for raw_l: Variant in res.get("launched", []):
		var l: Dictionary = raw_l as Dictionary
		var pilot: Dictionary = _state.get_pilot(str(l.get("pilot_id", "")))
		push_log_event({"type": "fighter_launched", "pilot": str(pilot.get("name", "")), "gender": str(pilot.get("gender", "m"))})
	if bool(res.get("ok", false)):
		set_speed(GeoscapeSim.Speed.FAST if _saved_speed_for_dispatch == GeoscapeSim.Speed.PAUSED else _saved_speed_for_dispatch)
	else:
		set_speed(_saved_speed_for_dispatch)
	refresh_all()


func _on_dispatch_cancelled() -> void:
	if _paused_for_dispatch:
		_paused_for_dispatch = false
		set_speed(_saved_speed_for_dispatch)


func _on_launch_fighter_pressed(fighter_id: String, pilot_id: String, ufo_id: String) -> void:
	var res: Dictionary = _sim.dispatch_fighter(fighter_id, pilot_id, ufo_id)
	if bool(res.get("ok", false)):
		_play_sfx("ui_confirm")
		var pilot: Dictionary = _state.get_pilot(pilot_id)
		push_log_event({"type": "fighter_launched", "pilot": str(pilot.get("name", "")), "gender": str(pilot.get("gender", "m"))})
		if _speed == GeoscapeSim.Speed.PAUSED:
			set_speed(GeoscapeSim.Speed.FAST)
	refresh_all()


func _on_interception_finished(result: Dictionary) -> void:
	push_log_event({"type": "interception_result", "result": result})
	if str(result.get("outcome_type", "")) == "crash_landed" and result.has("spawned_site_id"):
		_selected_kind = "site"
		_selected_id = str(result["spawned_site_id"])
	autosave_requested.emit()
	refresh_all()


func _on_interception_break_off(_fighter_id: String) -> void:
	refresh_all()


func _on_squad_checkbox_toggled(pressed: bool, soldier_id: String) -> void:
	if pressed:
		if not _selected_squad_ids.has(soldier_id) and _selected_squad_ids.size() < 3:
			_selected_squad_ids.append(soldier_id)
	else:
		_selected_squad_ids.erase(soldier_id)
	_refresh_inspector()


func _on_launch_transport_pressed(transport_id: String, site_id: String) -> void:
	var res: Dictionary = _sim.dispatch_transport(transport_id, site_id, _selected_squad_ids)
	if bool(res.get("ok", false)):
		_play_sfx("ui_confirm")
		_squad_initialized_for_site_id = ""
		push_log_event({"type": "transport_launched"})
		if _speed == GeoscapeSim.Speed.PAUSED:
			set_speed(GeoscapeSim.Speed.FAST)
	refresh_all()


func _on_veteran_restart_pressed() -> void:
	veteran_new_run_requested.emit()


# ------------------------------------------------------------------------------
# Event Log Localization
# ------------------------------------------------------------------------------

func _rerender_log() -> void:
	_event_log.clear()
	for ev: Dictionary in _log_entries:
		_event_log.append_text(_render_log_entry(ev) + "\n")


func _render_log_entry(ev: Dictionary) -> String:
	var ev_type: String = str(ev.get("type", ""))
	match ev_type:
		"ufo_detected":
			return _t("geoscape.log.ufo_detected", {
				"goal": _t("geoscape.goal." + str(ev.get("goal", "scout")), {}, "ufo_goal"),
				"continent": _t("geoscape.continent." + str(ev.get("continent_id", "europe")), {}, "continent"),
			})
		"ufo_goal_scout", "ufo_goal_propaganda":
			return _t("geoscape.log.ufo_goal_hit", {
				"delta": int(ev.get("delta", 3)),
				"continent": _t("geoscape.continent." + str(ev.get("continent_id", "europe")), {}, "continent"),
			})
		"site_spawned":
			return _t("geoscape.log.site_spawned", {
				"site": _t("geoscape.site_title." + str(ev.get("mission_type", "landed_ufo"))),
			})
		"site_expired":
			return _t("geoscape.log.site_expired", {
				"site": _t("geoscape.site_title." + str(ev.get("mission_type", "landed_ufo"))),
				"delta": int(ev.get("delta", 4)),
			})
		"fighter_launched":
			return _tg("geoscape.log.fighter_launched", str(ev.get("gender", "m")), {
				"pilot": str(ev.get("pilot", "")),
			})
		"interception_ready":
			return _t("geoscape.log.interception_ready")
		"interception_result":
			var res: Dictionary = ev.get("result", {}) as Dictionary
			var ot: String = str(res.get("outcome_type", "failed"))
			var g: String = str(res.get("pilot_gender", "m"))
			var pn: String = str(res.get("pilot_name", ""))
			if ot == "crash_landed":
				return _tg("intercept.result.crash_landed", g, {"pilot": pn, "xp": int(res.get("pilot_xp_gained", 0))})
			elif ot == "destroyed":
				return _tg("intercept.result.destroyed", g, {
					"pilot": pn,
					"credits": int(res.get("credits_gained", 0)),
					"exhaustion": int(res.get("exhaustion_gained", 0)),
					"xp": int(res.get("pilot_xp_gained", 0)),
				})
			elif bool(res.get("pilot_knocked_out_for_run", false)):
				return _tg("intercept.result.pilot_ko", g, {"pilot": pn, "dmg": int(res.get("fighter_damage_taken", 0))})
			return _tg("intercept.result.failed", g, {
				"pilot": pn,
				"dmg": int(res.get("fighter_damage_taken", 0)),
				"hp": int(res.get("fighter_remaining_hp", 0)),
			})
		"transport_launched":
			return _t("geoscape.log.transport_launched")
		"transfer_completed":
			var to_b: Dictionary = _state.get_base(str(ev.get("to_base_id", "")))
			var bnk: String = str(to_b.get("name_key", ""))
			var bname: String = _t(bnk, {"num": int(to_b.get("name_num", 1))}) if not bnk.is_empty() else str(to_b.get("name", ev.get("to_base_id", "")))
			return _t("geoscape.log.transfer_completed", {
				"kind": _t("base.transfer.kind." + str(ev.get("entity_kind", "soldier"))),
				"base": bname,
			})
		"mission_ready":
			return _t("geoscape.log.mission_ready")
		"mission_debrief_applied":
			return _t("geoscape.log.debrief_applied", {
				"credits": int(ev.get("credits", 0)),
				"delta": int(ev.get("alien_control_delta", 0)),
			})
		"funding_received":
			var net: int = int(ev.get("net", 0))
			return _tn("geoscape.log.funding_one", "geoscape.log.funding_many", absi(net), {"count": net})
		"facility_started":
			return _t("geoscape.log.facility_started", {
				"name": _t("geoscape.facility." + str(ev.get("facility_id", "")), {}, "facility"),
			})
		"facility_completed":
			return _t("geoscape.log.facility_completed", {
				"name": _t("geoscape.facility." + str(ev.get("facility_id", "")), {}, "facility"),
			})
		"base_built":
			return _t("geoscape.log.base_built", {
				"continent": _t("geoscape.continent." + str(ev.get("continent_id", "europe")), {}, "continent"),
			})
		"exhaustion_revealed":
			return _t("geoscape.log.exhaustion_revealed")
		"research_completed":
			return _t("geoscape.log.research_completed", {
				"tech": _t("data.technology.%s.name" % str(ev.get("tech_id", ""))),
			})
		"manufacturing_completed":
			var deliv_res: String = str(ev.get("delivered_resource", ""))
			if not deliv_res.is_empty():
				return _t("geoscape.log.material_synthesized", {
					"count": int(ev.get("quantity", 1)),
					"resource": _t("term.resource." + deliv_res, {}, "resource"),
				})
			return _t("geoscape.log.manufacturing_completed", {
				"item": _t("data.manufacturable.%s.name" % str(ev.get("manuf_id", ""))),
				"count": int(ev.get("quantity", 1)),
			})
		"consumable_low_stock":
			return _t("geoscape.log.consumable_low_stock", {
				"soldier": str(ev.get("soldier_name", "")),
				"skill": _t("data.skill.%s.name" % str(ev.get("skill_id", ""))),
				"charges": int(ev.get("charges", 0)),
				"max": int(ev.get("max_charges", 3)),
			})
		"special_mission_unlocked":
			return _t("geoscape.log.special_mission_unlocked", {
				"mission": _t("geoscape.site_title." + str(ev.get("mission_type", "mothership_finale"))),
			})
		"soldier_healed":
			return _tg("geoscape.log.soldier_healed", str(ev.get("gender", "m")), {
				"soldier": str(ev.get("soldier_name", "")),
				"assignment": _tg("base.assignment." + str(ev.get("assignment", "duty")), str(ev.get("gender", "m")), {}, "unit_assignment"),
			})
		"run_ended":
			return _t("geoscape.run_end." + str(ev.get("status", "defeat_control")))
		"error":
			return _t(str(ev.get("reason_key", "geoscape.error.invalid_dispatch")))
		_:
			return ""


# ------------------------------------------------------------------------------
# Helpers
# ------------------------------------------------------------------------------

func _get_base_display_name(base: Dictionary) -> String:
	var nk: String = str(base.get("name_key", ""))
	if not nk.is_empty():
		return _t(nk, {"num": int(base.get("name_num", 2))})
	return str(base.get("name", ""))


func _clear_children(container: Node) -> void:
	while container.get_child_count() > 0:
		var child: Node = container.get_child(0)
		container.remove_child(child)
		child.queue_free()


func _make_box(bg: Color, border: Color, border_w: int, radius: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.border_width_left = border_w
	box.border_width_top = border_w
	box.border_width_right = border_w
	box.border_width_bottom = border_w
	box.corner_radius_top_left = radius
	box.corner_radius_top_right = radius
	box.corner_radius_bottom_left = radius
	box.corner_radius_bottom_right = radius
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


func _get_loc() -> Node:
	var loop: MainLoop = Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root.get_node_or_null("Loc")
	return null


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


func _play_sfx(cue_id: String) -> void:
	var am: Node = _get_audio_manager()
	if am != null and am.has_method("play_sfx"):
		am.call("play_sfx", cue_id)
