# res://scripts/ui/finale_screen.gd
# Victory & Defeat Finale Screen for Project Star Squad (GDD v1.1).
# Celebrates all 3 Victory endings (military, harassment, diplomacy) and frames all 3 Defeat states
# encouragingly with persistent veteran carry-over showcase and newly unlocked trophies.
class_name FinaleScreen
extends Control

signal new_run_with_veterans_requested
signal main_menu_requested

const COLOR_CARD_BG := Color(0.102, 0.184, 0.294)
const COLOR_ACCENT_CYAN := Color(0.000, 0.831, 1.000)
const COLOR_ACCENT_GOLD := Color(1.000, 0.820, 0.400)
const COLOR_ACCENT_GREEN := Color(0.478, 0.898, 0.510)
const COLOR_ACCENT_PURPLE := Color(0.608, 0.365, 0.898)
const COLOR_ACCENT_RED := Color(0.902, 0.224, 0.275)

var _outcome_info: Dictionary = {}
var _run_state: RunState
var _profile: Dictionary = {}
var _trophy_flags: Dictionary = {}
var _ui_initialized: bool = false

var _header_panel: PanelContainer
var _header_title: Label
var _header_blurb: Label
var _language_option: OptionButton
var _trophy_banner: PanelContainer
var _trophy_label: Label
var _stats_header: Label
var _stats_grid: GridContainer
var _roster_header: Label
var _roster_hbox: HBoxContainer
var _new_run_button: Button
var _main_menu_button: Button


func _ready() -> void:
	_ensure_ui_initialized()
	if not _outcome_info.is_empty():
		refresh_ui()


func _ensure_ui_initialized() -> void:
	if _ui_initialized:
		return
	var root_vbox: VBoxContainer = $OuterMargin/Scroll/RootVBox
	_header_panel = root_vbox.get_node("HeaderPanel")
	_header_title = _header_panel.get_node("HeaderMargin/HeaderHBox/HeaderTextVBox/HeaderTitle")
	_header_blurb = _header_panel.get_node("HeaderMargin/HeaderHBox/HeaderTextVBox/HeaderBlurb")
	_language_option = _header_panel.get_node("HeaderMargin/HeaderHBox/LanguageOption")
	_trophy_banner = root_vbox.get_node("TrophyBanner")
	_trophy_label = _trophy_banner.get_node("TrophyMargin/TrophyLabel")
	_stats_header = root_vbox.get_node("StatsPanel/StatsMargin/StatsVBox/StatsHeader")
	_stats_grid = root_vbox.get_node("StatsPanel/StatsMargin/StatsVBox/StatsGrid")
	_roster_header = root_vbox.get_node("RosterPanel/RosterMargin/RosterVBox/RosterHeader")
	_roster_hbox = root_vbox.get_node("RosterPanel/RosterMargin/RosterVBox/RosterScroll/RosterHBox")
	_new_run_button = root_vbox.get_node("FooterHBox/NewRunVeteransButton")
	_main_menu_button = root_vbox.get_node("FooterHBox/MainMenuButton")

	_language_option.item_selected.connect(_on_language_option_selected)
	_new_run_button.pressed.connect(func() -> void:
		_play_sfx("ui_confirm")
		new_run_with_veterans_requested.emit()
	)
	_main_menu_button.pressed.connect(func() -> void:
		_play_sfx("ui_click")
		main_menu_requested.emit()
	)

	var loc: Node = _get_loc()
	if loc != null and loc.has_signal("locale_changed") and not loc.is_connected("locale_changed", _on_locale_changed):
		loc.connect("locale_changed", _on_locale_changed)

	_setup_language_selector()
	_ui_initialized = true


func _exit_tree() -> void:
	var loc: Node = _get_loc()
	if loc != null and loc.has_signal("locale_changed") and loc.is_connected("locale_changed", _on_locale_changed):
		loc.disconnect("locale_changed", _on_locale_changed)


func setup_finale(
	outcome_info: Dictionary,
	run_state: RunState,
	profile: Dictionary,
	trophy_flags: Dictionary = {}
) -> void:
	_outcome_info = outcome_info
	_run_state = run_state
	_profile = profile
	_trophy_flags = trophy_flags
	_ensure_ui_initialized()
	refresh_ui()


func get_header_title_text() -> String:
	_ensure_ui_initialized()
	return _header_title.text


func refresh_ui() -> void:
	_ensure_ui_initialized()
	var ending_id: String = str(_outcome_info.get("ending_id", "alien_control"))
	var accent: Color = _accent_for_ending(ending_id)

	_header_panel.add_theme_stylebox_override("panel", _make_box(Color(0.059, 0.114, 0.188), accent, 3, 10))
	_header_title.text = _t("finale." + ending_id + ".title")
	_header_title.add_theme_color_override("font_color", accent)
	_header_blurb.text = _t("finale." + ending_id + ".blurb")

	_refresh_trophy_banner()
	_refresh_stats_grid()
	_refresh_veteran_showcase()

	_new_run_button.text = _t("finale.button.new_run_veterans")
	_main_menu_button.text = _t("finale.button.main_menu")


func _refresh_trophy_banner() -> void:
	var is_new_end: bool = bool(_trophy_flags.get("is_new_ending", false)) and bool(_outcome_info.get("is_victory", false))
	var is_new_diff: bool = bool(_trophy_flags.get("is_new_difficulty", false)) and bool(_outcome_info.get("is_victory", false))
	_trophy_banner.visible = is_new_end or is_new_diff
	if not _trophy_banner.visible:
		return
	var parts: Array[String] = []
	var ending_id: String = str(_outcome_info.get("ending_id", ""))
	if is_new_end:
		parts.append(_t("finale.trophy.new_ending", {"ending": _t("menu.ending." + ending_id)}))
	if is_new_diff and _run_state != null:
		parts.append(_t("finale.trophy.new_difficulty", {
			"difficulty": _t("menu.difficulty." + _run_state.difficulty_tier + ".name", {}, "difficulty"),
		}))
	var sep: String = "  •  "
	_trophy_label.text = sep.join(parts)


func _refresh_stats_grid() -> void:
	_stats_header.text = _t("finale.header.stats")
	_clear_children(_stats_grid)
	var stats: Dictionary = _outcome_info.get("run_stats", {}) as Dictionary
	if stats.is_empty() and _run_state != null:
		stats = _run_state.run_stats

	var diff_id: String = _run_state.difficulty_tier if _run_state != null else "cadet"
	var days: int = 1
	var ac: int = 0
	if _run_state != null:
		days = int(floor(_run_state.game_hours / 24.0)) + 1
		ac = _run_state.alien_control

	var m_won: int = int(stats.get("missions_won", 0))
	var m_ret: int = int(stats.get("missions_retreated", 0))
	var u_crash: int = int(stats.get("ufos_crashed", 0))
	var u_dest: int = int(stats.get("ufos_destroyed", 0))
	var techs: int = int(stats.get("techs_researched", 0))

	_add_stat_card(_t("finale.stat.difficulty"), _t("menu.difficulty." + diff_id + ".name", {}, "difficulty"), COLOR_ACCENT_CYAN)
	_add_stat_card(_t("finale.stat.days"), _tn("finale.val.days_one", "finale.val.days_many", days, {"count": days}), COLOR_ACCENT_GOLD)
	_add_stat_card(_t("finale.stat.missions"), _t("finale.val.missions_split", {"won": m_won, "retreated": m_ret}), COLOR_ACCENT_GREEN)
	_add_stat_card(_t("finale.stat.ufos"), _t("finale.val.ufos_split", {"crashed": u_crash, "destroyed": u_dest}), COLOR_ACCENT_CYAN)
	_add_stat_card(_t("finale.stat.techs"), _tn("finale.val.techs_one", "finale.val.techs_many", techs, {"count": techs}), COLOR_ACCENT_PURPLE)
	_add_stat_card(_t("finale.stat.alien_control"), "%d%%" % ac, COLOR_ACCENT_RED if ac >= 70 else COLOR_ACCENT_GOLD)


func _add_stat_card(label_text: String, value_text: String, accent: Color) -> void:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", _make_box(COLOR_CARD_BG, accent, 2, 8))
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 10)
	m.add_theme_constant_override("margin_right", 10)
	m.add_theme_constant_override("margin_top", 8)
	m.add_theme_constant_override("margin_bottom", 8)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	var lbl := Label.new()
	lbl.text = label_text
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.add_theme_color_override("font_color", Color(0.75, 0.85, 0.95))
	var val := Label.new()
	val.text = value_text
	val.add_theme_font_size_override("font_size", 16)
	val.add_theme_color_override("font_color", accent)
	v.add_child(lbl)
	v.add_child(val)
	m.add_child(v)
	panel.add_child(m)
	_stats_grid.add_child(panel)


func _refresh_veteran_showcase() -> void:
	_roster_header.text = _t("finale.header.veterans")
	_clear_children(_roster_hbox)

	var ko_ids: Dictionary = {}
	if _run_state != null:
		for rs: Dictionary in _run_state.soldiers:
			if bool(rs.get("knocked_out_for_run", false)):
				ko_ids[str(rs.get("id", ""))] = true
		for rp: Dictionary in _run_state.pilots:
			if bool(rp.get("knocked_out_for_run", false)):
				ko_ids[str(rp.get("id", ""))] = true

	for raw_s: Variant in _profile.get("persistent_soldiers", []):
		if typeof(raw_s) != TYPE_DICTIONARY:
			continue
		var sd: Dictionary = raw_s as Dictionary
		var uid: String = str(sd.get("id", ""))
		var role_id: String = str(sd.get("role", "assault"))
		var role_label: String = _t(str(sd.get("role_key", "")), {}, "role") if not str(sd.get("role_key", "")).is_empty() else _t("data.role." + role_id + ".name")
		var g: String = str(sd.get("gender", "m"))
		var status_text: String = _tg("finale.veteran.ko_heals", g, {"name": str(sd.get("name", ""))}) if ko_ids.has(uid) else _tg("finale.veteran.saved", g, {"name": str(sd.get("name", ""))})
		_add_showcase_card(
			str(sd.get("name", "")),
			role_label,
			int(sd.get("xp", 0)),
			(sd.get("unlocked_skills", []) as Array).size(),
			status_text,
			AssetLibrary.get_role_portrait(role_id),
			COLOR_ACCENT_GOLD if ko_ids.has(uid) else COLOR_ACCENT_CYAN
		)

	for raw_p: Variant in _profile.get("persistent_pilots", []):
		if typeof(raw_p) != TYPE_DICTIONARY:
			continue
		var pd: Dictionary = raw_p as Dictionary
		var uid: String = str(pd.get("id", ""))
		var g: String = str(pd.get("gender", "m"))
		var status_text: String = _tg("finale.veteran.ko_heals", g, {"name": str(pd.get("name", ""))}) if ko_ids.has(uid) else _tg("finale.veteran.saved", g, {"name": str(pd.get("name", ""))})
		_add_showcase_card(
			str(pd.get("name", "")),
			_t("menu.veteran.pilot_role", {}, "role"),
			int(pd.get("xp", 0)),
			(pd.get("unlocked_skills", []) as Array).size(),
			status_text,
			AssetLibrary.get_pilot_portrait(uid),
			COLOR_ACCENT_GOLD
		)


func _add_showcase_card(
	unit_name: String,
	role_text: String,
	xp: int,
	skill_count: int,
	status_text: String,
	portrait: Texture2D,
	accent: Color
) -> void:
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(230, 0)
	card.add_theme_stylebox_override("panel", _make_box(COLOR_CARD_BG, accent, 2, 8))
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 10)
	m.add_theme_constant_override("margin_right", 10)
	m.add_theme_constant_override("margin_top", 8)
	m.add_theme_constant_override("margin_bottom", 8)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)

	var top_h := HBoxContainer.new()
	top_h.add_theme_constant_override("separation", 8)
	if portrait != null:
		var portrait_rect := TextureRect.new()
		portrait_rect.custom_minimum_size = Vector2(44, 44)
		portrait_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		portrait_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		portrait_rect.texture = portrait
		top_h.add_child(portrait_rect)

	var info_v := VBoxContainer.new()
	info_v.add_theme_constant_override("separation", 1)
	var n_lbl := Label.new()
	var header_text: String = "%s · %s" % [unit_name, role_text]
	n_lbl.text = header_text
	n_lbl.add_theme_font_size_override("font_size", 13)
	n_lbl.add_theme_color_override("font_color", accent)
	info_v.add_child(n_lbl)

	var xp_lbl := Label.new()
	xp_lbl.text = _tn("menu.veteran.skills_one", "menu.veteran.skills_many", skill_count, {"count": skill_count}) + "  ·  XP %d" % xp
	xp_lbl.add_theme_font_size_override("font_size", 11)
	info_v.add_child(xp_lbl)
	top_h.add_child(info_v)
	v.add_child(top_h)

	var st_lbl := Label.new()
	st_lbl.text = status_text
	st_lbl.add_theme_font_size_override("font_size", 11)
	st_lbl.add_theme_color_override("font_color", COLOR_ACCENT_GREEN)
	st_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(st_lbl)

	m.add_child(v)
	card.add_child(m)
	_roster_hbox.add_child(card)


func _accent_for_ending(ending_id: String) -> Color:
	match ending_id:
		"military":
			return COLOR_ACCENT_CYAN
		"harassment":
			return COLOR_ACCENT_GREEN
		"diplomacy":
			return COLOR_ACCENT_PURPLE
		"bankruptcy":
			return COLOR_ACCENT_GOLD
		_:
			return COLOR_ACCENT_RED


func _setup_language_selector() -> void:
	_language_option.clear()
	var loc: Node = _get_loc()
	if loc == null:
		return
	var locales: Array = loc.get("LOCALES") as Array
	var active_code: String = str(loc.call("get_locale"))
	var selected_idx: int = 0
	for i: int in range(locales.size()):
		var code: String = str(locales[i])
		_language_option.add_item(str(loc.call("get_locale_display_name", code)), i)
		if code == active_code:
			selected_idx = i
	_language_option.select(selected_idx)


func _on_language_option_selected(index: int) -> void:
	var loc: Node = _get_loc()
	if loc == null:
		return
	var locales: Array = loc.get("LOCALES") as Array
	if index >= 0 and index < locales.size():
		loc.call("set_locale", str(locales[index]))


func _on_locale_changed(locale_code: String) -> void:
	var loc: Node = _get_loc()
	if loc != null:
		var locales: Array = loc.get("LOCALES") as Array
		var idx: int = locales.find(locale_code)
		if idx >= 0 and _language_option.selected != idx:
			_language_option.select(idx)
	refresh_ui()


func _clear_children(container: Node) -> void:
	if container == null:
		return
	for child: Node in container.get_children():
		container.remove_child(child)
		child.queue_free()


func _make_box(bg: Color, border: Color, border_w: int, radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.border_width_left = border_w
	sb.border_width_top = border_w
	sb.border_width_right = border_w
	sb.border_width_bottom = border_w
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_left = radius
	sb.corner_radius_bottom_right = radius
	return sb


func _get_loc() -> Node:
	var ml: MainLoop = Engine.get_main_loop()
	if ml is SceneTree:
		return (ml as SceneTree).root.get_node_or_null("Loc")
	return null


func _play_sfx(cue_id: String) -> void:
	var ml: MainLoop = Engine.get_main_loop()
	if ml is SceneTree:
		var am: Node = (ml as SceneTree).root.get_node_or_null("AudioManager")
		if am != null and am.has_method("play_sfx"):
			am.call("play_sfx", cue_id)


func _t(key: String, params: Dictionary = {}, ctx: String = "") -> String:
	var loc: Node = _get_loc()
	if loc != null:
		return str(loc.call("t", key, params, ctx))
	return key


func _tn(singular: String, plural: String, count: int, params: Dictionary = {}, ctx: String = "") -> String:
	var loc: Node = _get_loc()
	if loc != null:
		return str(loc.call("tn", singular, plural, count, params, ctx))
	return singular


func _tg(key: String, gender: String, params: Dictionary = {}, ctx: String = "") -> String:
	var loc: Node = _get_loc()
	if loc != null:
		return str(loc.call("tg", key, gender, params, ctx))
	return key
