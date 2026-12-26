# res://scripts/ui/new_run_screen.gd
# New Run / Main Menu & Difficulty Selection Screen for Project Star Squad (GDD v1.1).
# Displays career trophies (with 2 hidden victory paths masked as "???"), Continue Campaign card,
# 4 difficulty tiers, and persistent veteran roster preview.
class_name NewRunScreen
extends Control

signal continue_run_requested
signal start_new_run_requested(difficulty_tier: String)
signal reset_profile_requested
signal options_requested
signal save_slot_selected(slot: int)
signal quit_game_requested

const DIFFICULTY_IDS: Array[String] = ["cadet", "commander", "hero", "legend"]
const ENDING_IDS: Array[String] = ["military", "harassment", "diplomacy"]

const COLOR_CARD_BG := Color(0.102, 0.184, 0.294)
const COLOR_CARD_SELECTED := Color(0.125, 0.265, 0.420)
const COLOR_ACCENT_CYAN := Color(0.000, 0.831, 1.000)
const COLOR_ACCENT_GOLD := Color(1.000, 0.820, 0.400)
const COLOR_ACCENT_GREEN := Color(0.478, 0.898, 0.510)
const COLOR_ACCENT_PURPLE := Color(0.608, 0.365, 0.898)
const COLOR_ACCENT_RED := Color(0.902, 0.224, 0.275)
const COLOR_MUTED := Color(0.55, 0.65, 0.78)

var _profile: Dictionary = {}
var _active_preview: Dictionary = {"exists": false}
var _slot_previews: Array = []
var _active_slot: int = 1
var _slots_hbox: HBoxContainer
var _selected_difficulty: String = "cadet"
var _ui_initialized: bool = false
var _confirming_overwrite: bool = false
var _confirming_reset: bool = false

var _title_label: Label
var _subtitle_label: Label
var _options_button: Button
var _runs_won_label: Label
var _trophies_hbox: HBoxContainer
var _continue_panel: PanelContainer
var _continue_title_label: Label
var _continue_stats_label: Label
var _continue_button: Button
var _difficulty_header: Label
var _difficulty_grid: GridContainer
var _roster_header: Label
var _roster_hbox: HBoxContainer
var _roster_flow: HFlowContainer
var _roster_expand_button: Button
var _roster_expanded: bool = false
var _visible_soldier_count: int = 0
var _visible_pilot_count: int = 0
var _confirm_panel: PanelContainer
var _confirm_label: Label
var _confirm_yes_button: Button
var _confirm_cancel_button: Button
var _start_new_button: Button
var _reset_button: Button
var _quit_button: Button
var _ending_badge_texts: Array[String] = []


func _ready() -> void:
	_ensure_ui_initialized()
	refresh_ui()


func _ensure_ui_initialized() -> void:
	if _ui_initialized:
		return
	var root_vbox: VBoxContainer = $OuterMargin/Scroll/RootVBox
	_title_label = root_vbox.get_node("HeaderPanel/HeaderMargin/HeaderVBox/HeaderTop/TitleVBox/TitleLabel")
	_subtitle_label = root_vbox.get_node("HeaderPanel/HeaderMargin/HeaderVBox/HeaderTop/TitleVBox/SubtitleLabel")
	_options_button = root_vbox.get_node("HeaderPanel/HeaderMargin/HeaderVBox/HeaderTop/OptionsButton")
	_runs_won_label = root_vbox.get_node("HeaderPanel/HeaderMargin/HeaderVBox/TrophyRow/RunsWonLabel")
	_trophies_hbox = root_vbox.get_node("HeaderPanel/HeaderMargin/HeaderVBox/TrophyRow/TrophiesHBox")

	_continue_panel = root_vbox.get_node("ContinuePanel")
	_slots_hbox = HBoxContainer.new()
	_slots_hbox.add_theme_constant_override("separation", 10)
	_slots_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	root_vbox.add_child(_slots_hbox)
	root_vbox.move_child(_slots_hbox, _continue_panel.get_index())
	_continue_title_label = _continue_panel.get_node("ContinueMargin/ContinueHBox/ContinueTextVBox/ContinueTitle")
	_continue_stats_label = _continue_panel.get_node("ContinueMargin/ContinueHBox/ContinueTextVBox/ContinueStats")
	_continue_button = _continue_panel.get_node("ContinueMargin/ContinueHBox/ContinueButton")

	_difficulty_header = root_vbox.get_node("DifficultyPanel/DiffMargin/DiffVBox/DiffHeader")
	_difficulty_grid = root_vbox.get_node("DifficultyPanel/DiffMargin/DiffVBox/DiffGrid")

	_roster_header = root_vbox.get_node("RosterPanel/RosterMargin/RosterVBox/RosterHeader")
	_roster_hbox = root_vbox.get_node("RosterPanel/RosterMargin/RosterVBox/RosterScroll/RosterHBox")
	var roster_vbox: VBoxContainer = root_vbox.get_node("RosterPanel/RosterMargin/RosterVBox")
	var roster_scroll: ScrollContainer = root_vbox.get_node("RosterPanel/RosterMargin/RosterVBox/RosterScroll")
	var header_row := HBoxContainer.new()
	header_row.add_theme_constant_override("separation", 10)
	roster_vbox.add_child(header_row)
	roster_vbox.move_child(header_row, _roster_header.get_index())
	roster_vbox.remove_child(_roster_header)
	_roster_header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_row.add_child(_roster_header)
	_roster_expand_button = Button.new()
	_roster_expand_button.custom_minimum_size = Vector2(140, 28)
	_roster_expand_button.visible = false
	_roster_expand_button.pressed.connect(func() -> void:
		_play_sfx("ui_click")
		toggle_roster_expanded()
	)
	header_row.add_child(_roster_expand_button)
	_roster_flow = HFlowContainer.new()
	_roster_flow.add_theme_constant_override("h_separation", 10)
	_roster_flow.add_theme_constant_override("v_separation", 8)
	_roster_flow.visible = false
	roster_vbox.add_child(_roster_flow)
	roster_vbox.move_child(_roster_flow, roster_scroll.get_index() + 1)

	_confirm_panel = root_vbox.get_node("ConfirmPanel")
	_confirm_label = _confirm_panel.get_node("ConfirmMargin/ConfirmHBox/ConfirmLabel")
	_confirm_yes_button = _confirm_panel.get_node("ConfirmMargin/ConfirmHBox/ConfirmYesButton")
	_confirm_cancel_button = _confirm_panel.get_node("ConfirmMargin/ConfirmHBox/ConfirmCancelButton")

	_start_new_button = root_vbox.get_node("FooterHBox/StartNewButton")
	_reset_button = root_vbox.get_node("FooterHBox/ResetProfileButton")
	var footer_hbox: HBoxContainer = root_vbox.get_node("FooterHBox")
	_quit_button = Button.new()
	_quit_button.name = "QuitGameButton"
	_quit_button.custom_minimum_size = Vector2(140, 46)
	_quit_button.add_theme_font_size_override("font_size", 13)
	_quit_button.visible = not OS.has_feature("web")
	_quit_button.pressed.connect(func() -> void:
		_play_sfx("ui_cancel")
		quit_game_requested.emit()
	)
	footer_hbox.add_child(_quit_button)

	_options_button.pressed.connect(func() -> void:
		_play_sfx("ui_click")
		options_requested.emit()
	)
	_continue_button.pressed.connect(func() -> void:
		_play_sfx("ui_confirm")
		continue_run_requested.emit()
	)
	_start_new_button.pressed.connect(_on_start_new_pressed)
	_reset_button.pressed.connect(_on_reset_pressed)
	_confirm_yes_button.pressed.connect(_on_confirm_yes_pressed)
	_confirm_cancel_button.pressed.connect(_on_confirm_cancel_pressed)

	var loc: Node = _get_loc()
	if loc != null and loc.has_signal("locale_changed") and not loc.is_connected("locale_changed", _on_locale_changed):
		loc.connect("locale_changed", _on_locale_changed)

	_ui_initialized = true


func _exit_tree() -> void:
	var loc: Node = _get_loc()
	if loc != null and loc.has_signal("locale_changed") and loc.is_connected("locale_changed", _on_locale_changed):
		loc.disconnect("locale_changed", _on_locale_changed)


func setup_screen(profile: Dictionary, active_run_preview: Dictionary, slot_previews: Array = [], active_slot: int = 1) -> void:
	_profile = profile
	_active_preview = active_run_preview
	_slot_previews = slot_previews
	_active_slot = active_slot
	_confirming_overwrite = false
	_confirming_reset = false
	_ensure_ui_initialized()
	refresh_ui()


func get_start_new_run_button() -> Button:
	_ensure_ui_initialized()
	return _start_new_button


func get_continue_button() -> Button:
	_ensure_ui_initialized()
	return _continue_button


func get_title_text() -> String:
	_ensure_ui_initialized()
	return _title_label.text


func get_ending_badge_texts() -> Array[String]:
	return _ending_badge_texts.duplicate()


func get_visible_veteran_counts() -> Dictionary:
	_ensure_ui_initialized()
	return {
		"soldiers": _visible_soldier_count,
		"pilots": _visible_pilot_count,
		"expanded": _roster_expanded,
		"has_toggle": _roster_expand_button != null and _roster_expand_button.visible,
	}


func toggle_roster_expanded() -> void:
	_roster_expanded = not _roster_expanded
	_ensure_ui_initialized()
	_refresh_roster_preview()


func refresh_ui() -> void:
	_ensure_ui_initialized()
	_title_label.text = _t("menu.title")
	_subtitle_label.text = _t("menu.subtitle")

	var runs_won: int = int(_profile.get("runs_won", 0))
	_runs_won_label.text = _tn("menu.trophy.runs_won_one", "menu.trophy.runs_won_many", runs_won, {"count": runs_won})

	_refresh_trophies()
	_refresh_continue_card()
	_refresh_difficulty_cards()
	_refresh_roster_preview()
	_refresh_confirm_panel()

	_start_new_button.text = _t("menu.button.start_new_run")
	_reset_button.text = _t("menu.button.reset_profile")
	if _quit_button != null:
		_quit_button.text = _t("options.button.quit_game")
		_quit_button.visible = not OS.has_feature("web")
	if _options_button != null:
		_options_button.text = _t("hud.button.options")


func setup_tutorial_controls(_enabled: bool) -> void:
	# Tutorial controls now live inside the dedicated OptionsModal.
	pass


func _refresh_trophies() -> void:
	_clear_children(_trophies_hbox)
	_ending_badge_texts.clear()
	var discovered: Array = _profile.get("discovered_endings", []) as Array
	for eid: String in ENDING_IDS:
		var is_found: bool = discovered.has(eid)
		var is_hidden_slot: bool = (eid != "military" and not is_found)

		var badge_panel := PanelContainer.new()
		var border_col: Color = COLOR_MUTED
		var text_col: Color = COLOR_MUTED
		var txt: String = ""
		if is_hidden_slot:
			txt = _t("menu.ending.hidden")
		elif eid == "military":
			txt = _t("menu.ending.military")
			if is_found:
				border_col = COLOR_ACCENT_GOLD
				text_col = COLOR_ACCENT_GOLD
			else:
				border_col = COLOR_ACCENT_CYAN
				text_col = Color(0.82, 0.90, 1.0)
		elif eid == "harassment":
			txt = _t("menu.ending.harassment")
			border_col = COLOR_ACCENT_GREEN
			text_col = COLOR_ACCENT_GREEN
		else:
			txt = _t("menu.ending.diplomacy")
			border_col = COLOR_ACCENT_PURPLE
			text_col = COLOR_ACCENT_PURPLE

		_ending_badge_texts.append(txt)
		badge_panel.add_theme_stylebox_override("panel", _make_box(Color(0.06, 0.12, 0.21), border_col, 2, 6))
		var m := MarginContainer.new()
		m.add_theme_constant_override("margin_left", 10)
		m.add_theme_constant_override("margin_right", 10)
		m.add_theme_constant_override("margin_top", 4)
		m.add_theme_constant_override("margin_bottom", 4)
		var lbl := Label.new()
		lbl.text = txt
		lbl.add_theme_font_size_override("font_size", 12)
		lbl.add_theme_color_override("font_color", text_col)
		m.add_child(lbl)
		badge_panel.add_child(m)
		_trophies_hbox.add_child(badge_panel)


func _refresh_continue_card() -> void:
	if _slots_hbox != null:
		_clear_children(_slots_hbox)
		_slots_hbox.visible = not _slot_previews.is_empty()
		for raw_sp: Variant in _slot_previews:
			var sp: Dictionary = raw_sp as Dictionary
			var s_num: int = int(sp.get("slot", 1))
			var is_active: bool = (s_num == _active_slot)
			var btn := Button.new()
			btn.custom_minimum_size = Vector2(210, 34)
			if bool(sp.get("exists", false)):
				var d_id: String = str(sp.get("difficulty_tier", "cadet"))
				var dy: int = int(floor(float(sp.get("game_hours", 0.0)) / 24.0)) + 1
				btn.text = _t("menu.slot.filled", {
					"slot": s_num,
					"diff": _t("menu.difficulty." + d_id + ".name", {}, "difficulty"),
					"day": dy,
				})
			else:
				btn.text = _t("menu.slot.empty", {"slot": s_num})
			UiButtonStyler.style_chip(btn, is_active, COLOR_ACCENT_CYAN, 12.0, 5.0)
			btn.pressed.connect(func() -> void:
				_play_sfx("ui_click")
				save_slot_selected.emit(s_num)
			)
			_slots_hbox.add_child(btn)
	var exists: bool = bool(_active_preview.get("exists", false))
	_continue_panel.visible = exists
	if not exists:
		return
	_continue_title_label.text = _t("menu.continue.title")
	var diff_id: String = str(_active_preview.get("difficulty_tier", "cadet"))
	var day: int = int(floor(float(_active_preview.get("game_hours", 0.0)) / 24.0)) + 1
	var ac: int = int(_active_preview.get("alien_control", 0))
	var cr: int = int(_active_preview.get("credits", 0))
	var won: int = int(_active_preview.get("missions_won", 0))
	_continue_stats_label.text = _t("menu.continue.summary", {
		"difficulty": _t("menu.difficulty." + diff_id + ".name", {}, "difficulty"),
		"day": day,
		"control": ac,
		"credits": cr,
		"missions": won,
	})
	_continue_button.text = _t("menu.button.continue")


func _refresh_difficulty_cards() -> void:
	_difficulty_header.text = _t("menu.header.difficulty")
	_clear_children(_difficulty_grid)
	var completed: Array = _profile.get("completed_difficulties", []) as Array

	for did: String in DIFFICULTY_IDS:
		var is_selected: bool = (_selected_difficulty == did)
		var is_done: bool = completed.has(did)

		var btn := Button.new()
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, 86)
		var bg: Color = COLOR_CARD_SELECTED if is_selected else COLOR_CARD_BG
		var bd: Color = COLOR_ACCENT_CYAN if is_selected else (COLOR_ACCENT_GOLD if is_done else Color(0.25, 0.42, 0.62))
		UiButtonStyler.style_card_button(btn, bg, bd, is_selected, 8, 12.0, 8.0)
		btn.pressed.connect(_on_difficulty_selected.bind(did))

		var title_line: String = _t("menu.difficulty." + did + ".name", {}, "difficulty")
		if is_done:
			title_line = _t("menu.difficulty.completed_star", {"name": title_line})
		var desc_line: String = _t("menu.difficulty." + did + ".desc")
		var btn_label: String = "%s\n%s" % [title_line, desc_line]
		btn.text = btn_label
		btn.add_theme_font_size_override("font_size", 13)
		btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
		_difficulty_grid.add_child(btn)


func _refresh_roster_preview() -> void:
	_roster_header.text = _t("menu.header.veterans")
	_clear_children(_roster_hbox)
	if _roster_flow != null:
		_clear_children(_roster_flow)

	var all_soldiers: Array[Dictionary] = []
	for raw_s: Variant in _profile.get("persistent_soldiers", []):
		if typeof(raw_s) == TYPE_DICTIONARY:
			all_soldiers.append(raw_s as Dictionary)
	all_soldiers.sort_custom(_compare_veteran_desc)

	var all_pilots: Array[Dictionary] = []
	for raw_p: Variant in _profile.get("persistent_pilots", []):
		if typeof(raw_p) == TYPE_DICTIONARY:
			all_pilots.append(raw_p as Dictionary)
	all_pilots.sort_custom(_compare_veteran_desc)

	var needs_toggle: bool = (all_soldiers.size() > 5 or all_pilots.size() > 3)
	if _roster_expand_button != null:
		_roster_expand_button.visible = needs_toggle
		_roster_expand_button.text = _t("menu.button.collapse_roster") if _roster_expanded else _t("menu.button.expand_roster")

	var show_soldiers: int = all_soldiers.size() if _roster_expanded else mini(5, all_soldiers.size())
	var show_pilots: int = all_pilots.size() if _roster_expanded else mini(3, all_pilots.size())
	_visible_soldier_count = show_soldiers
	_visible_pilot_count = show_pilots

	var roster_scroll: ScrollContainer = _roster_hbox.get_parent() as ScrollContainer
	if _roster_expanded and _roster_flow != null:
		roster_scroll.visible = false
		_roster_flow.visible = true
	else:
		roster_scroll.visible = true
		if _roster_flow != null:
			_roster_flow.visible = false

	var target_container: Container = _roster_hbox
	if _roster_expanded and _roster_flow != null:
		target_container = _roster_flow

	for i: int in range(show_soldiers):
		var sd: Dictionary = all_soldiers[i]
		var role_id: String = str(sd.get("role", "assault"))
		var role_label: String = _t(str(sd.get("role_key", "")), {}, "role") if not str(sd.get("role_key", "")).is_empty() else _t("data.role." + role_id + ".name")
		var tex: Texture2D = AssetLibrary.get_role_portrait(role_id)
		_add_veteran_chip_to(
			target_container,
			str(sd.get("name", "")),
			role_label,
			int(sd.get("xp", 0)),
			_best_stat_line(sd.get("attributes", {}) as Dictionary),
			(sd.get("unlocked_skills", []) as Array).size(),
			tex,
			COLOR_ACCENT_CYAN
		)

	for j: int in range(show_pilots):
		var pd: Dictionary = all_pilots[j]
		var tex: Texture2D = AssetLibrary.get_pilot_portrait(str(pd.get("id", "")))
		_add_veteran_chip_to(
			target_container,
			str(pd.get("name", "")),
			_t("menu.veteran.pilot_role", {}, "role"),
			int(pd.get("xp", 0)),
			_best_stat_line(pd.get("attributes", {}) as Dictionary),
			(pd.get("unlocked_skills", []) as Array).size(),
			tex,
			COLOR_ACCENT_GOLD
		)


func _compare_veteran_desc(a: Dictionary, b: Dictionary) -> bool:
	var xa: int = int(a.get("xp", 0))
	var xb: int = int(b.get("xp", 0))
	if xa != xb:
		return xa > xb
	var sa: int = 0
	for v: Variant in (a.get("attributes", {}) as Dictionary).values():
		sa += int(v)
	var sb: int = 0
	for v: Variant in (b.get("attributes", {}) as Dictionary).values():
		sb += int(v)
	return sa > sb


func _add_veteran_chip_to(
	parent: Container,
	unit_name: String,
	role_label: String,
	xp: int,
	best_stat: String,
	skill_count: int,
	portrait: Texture2D,
	accent: Color
) -> void:
	var prev_parent: HBoxContainer = _roster_hbox
	_add_veteran_chip(unit_name, role_label, xp, best_stat, skill_count, portrait, accent)
	if parent != prev_parent and prev_parent.get_child_count() > 0:
		var chip: Node = prev_parent.get_child(prev_parent.get_child_count() - 1)
		prev_parent.remove_child(chip)
		parent.add_child(chip)


func _add_veteran_chip(
	unit_name: String,
	role_text: String,
	xp: int,
	top_stat: String,
	skill_count: int,
	portrait: Texture2D,
	accent: Color
) -> void:
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(215, 0)
	card.add_theme_stylebox_override("panel", _make_box(COLOR_CARD_BG, accent, 2, 8))

	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 8)
	m.add_theme_constant_override("margin_right", 8)
	m.add_theme_constant_override("margin_top", 8)
	m.add_theme_constant_override("margin_bottom", 8)

	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)

	if portrait != null:
		var portrait_rect := TextureRect.new()
		portrait_rect.custom_minimum_size = Vector2(46, 46)
		portrait_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		portrait_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		portrait_rect.texture = portrait
		h.add_child(portrait_rect)

	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 2)

	var name_lbl := Label.new()
	var unit_header: String = "%s · %s" % [unit_name, role_text]
	name_lbl.text = unit_header
	name_lbl.add_theme_font_size_override("font_size", 13)
	name_lbl.add_theme_color_override("font_color", accent)
	v.add_child(name_lbl)

	var stat_lbl := Label.new()
	stat_lbl.text = _t("menu.veteran.stats", {"xp": xp, "top": top_stat})
	stat_lbl.add_theme_font_size_override("font_size", 11)
	v.add_child(stat_lbl)

	var sk_lbl := Label.new()
	sk_lbl.text = _tn("menu.veteran.skills_one", "menu.veteran.skills_many", skill_count, {"count": skill_count})
	sk_lbl.add_theme_font_size_override("font_size", 11)
	sk_lbl.add_theme_color_override("font_color", COLOR_ACCENT_GREEN)
	v.add_child(sk_lbl)

	h.add_child(v)
	m.add_child(h)
	card.add_child(m)
	_roster_hbox.add_child(card)


func _refresh_confirm_panel() -> void:
	var show_confirm: bool = _confirming_overwrite or _confirming_reset
	_confirm_panel.visible = show_confirm
	if not show_confirm:
		return
	if _confirming_overwrite:
		_confirm_label.text = _t("menu.confirm.overwrite_run")
		_confirm_yes_button.text = _t("menu.confirm.overwrite_yes")
	else:
		_confirm_label.text = _t("menu.confirm.reset_profile")
		_confirm_yes_button.text = _t("menu.confirm.reset_yes")
	_confirm_cancel_button.text = _t("menu.confirm.cancel")


func _on_difficulty_selected(did: String) -> void:
	_play_sfx("ui_click")
	_selected_difficulty = did
	_refresh_difficulty_cards()


func _on_start_new_pressed() -> void:
	if bool(_active_preview.get("exists", false)):
		_play_sfx("ui_click")
		_confirming_overwrite = true
		_confirming_reset = false
		_refresh_confirm_panel()
	else:
		_play_sfx("ui_confirm")
		start_new_run_requested.emit(_selected_difficulty)


func _on_reset_pressed() -> void:
	_play_sfx("ui_click")
	_confirming_reset = true
	_confirming_overwrite = false
	_refresh_confirm_panel()


func _on_confirm_yes_pressed() -> void:
	if _confirming_overwrite:
		_play_sfx("ui_confirm")
		_confirming_overwrite = false
		_refresh_confirm_panel()
		start_new_run_requested.emit(_selected_difficulty)
	elif _confirming_reset:
		_play_sfx("ui_cancel")
		_confirming_reset = false
		_refresh_confirm_panel()
		reset_profile_requested.emit()


func _on_confirm_cancel_pressed() -> void:
	_play_sfx("ui_cancel")
	_confirming_overwrite = false
	_confirming_reset = false
	_refresh_confirm_panel()


func _on_locale_changed(_locale_code: String) -> void:
	refresh_ui()


func _best_stat_line(attrs: Dictionary) -> String:
	var best_key: String = ""
	var best_val: int = 0
	for k: Variant in attrs:
		var val: int = int(attrs[k])
		if val > best_val:
			best_val = val
			best_key = str(k)
	if best_key.is_empty():
		return "-"
	return "%s %d" % [_t("term.attr_abbr." + best_key, {}, "attribute_abbr"), best_val]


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
