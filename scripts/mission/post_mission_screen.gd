# res://scripts/mission/post_mission_screen.gd
# Container-based Post-Mission Debrief & Stats Screen overlay (GDD v1.1).
# Fully localized via Loc with live language switching and zero orphan-node leaks.
class_name PostMissionScreen
extends Control

signal new_mission_requested
signal continue_requested

const ROLE_COLORS: Dictionary = {
	"assault": Color(0.902, 0.224, 0.275), # #E63946
	"sniper": Color(0.227, 0.525, 1.000),  # #3A86FF
	"tech": Color(0.000, 0.831, 1.000),    # #00D4FF
	"envoy": Color(0.608, 0.365, 0.898),   # #9B5DE5
}

const COLOR_CARD_BG := Color(0.102, 0.184, 0.294)       # #1A2F4B
const COLOR_ACCENT_CYAN := Color(0.000, 0.831, 1.000)   # #00D4FF
const COLOR_ACCENT_GOLD := Color(1.000, 0.820, 0.400)   # #FFD166
const COLOR_ACCENT_GREEN := Color(0.478, 0.898, 0.510)  # #7AE582
const COLOR_ACCENT_RED := Color(0.902, 0.224, 0.275)    # #E63946
const COLOR_ACCENT_MAGENTA := Color(0.878, 0.251, 0.984) # #E040FB

var _summary: Dictionary = {}
var _ui_initialized: bool = false

var _header_banner: PanelContainer
var _header_title: Label
var _header_subtitle: Label
var _locale_option: OptionButton
var _telemetry_hbox: HBoxContainer
var _squad_section_header: Label
var _squad_cards_hbox: HBoxContainer
var _loot_header: Label
var _xp_row_label: Label
var _credits_icon: TextureRect
var _credits_breakdown_label: Label
var _resources_flow: HFlowContainer
var _tech_header: Label
var _tech_list_vbox: VBoxContainer
var _impact_list_vbox: VBoxContainer
var _continue_button: Button
var _new_mission_button: Button


func _ready() -> void:
	_ensure_ui_initialized()
	if not _summary.is_empty():
		_render_summary()


func _ensure_ui_initialized() -> void:
	if _ui_initialized:
		return
	_header_banner = $OuterMargin/ModalPanel/ModalMargin/ModalVBox/HeaderBanner
	_header_title = $OuterMargin/ModalPanel/ModalMargin/ModalVBox/HeaderBanner/HeaderMargin/HeaderHBox/HeaderTextVBox/HeaderTitle
	_header_subtitle = $OuterMargin/ModalPanel/ModalMargin/ModalVBox/HeaderBanner/HeaderMargin/HeaderHBox/HeaderTextVBox/HeaderSubtitle
	_locale_option = $OuterMargin/ModalPanel/ModalMargin/ModalVBox/HeaderBanner/HeaderMargin/HeaderHBox/LocaleOption
	_telemetry_hbox = $OuterMargin/ModalPanel/ModalMargin/ModalVBox/BodyScroll/BodyVBox/TelemetryCard/TelemetryMargin/TelemetryHBox
	_squad_section_header = $OuterMargin/ModalPanel/ModalMargin/ModalVBox/BodyScroll/BodyVBox/SquadSectionHeader
	_squad_cards_hbox = $OuterMargin/ModalPanel/ModalMargin/ModalVBox/BodyScroll/BodyVBox/SquadCardsHBox
	_loot_header = $OuterMargin/ModalPanel/ModalMargin/ModalVBox/BodyScroll/BodyVBox/BottomCardsHBox/LootCard/LootMargin/LootVBox/LootHeader
	_xp_row_label = $OuterMargin/ModalPanel/ModalMargin/ModalVBox/BodyScroll/BodyVBox/BottomCardsHBox/LootCard/LootMargin/LootVBox/XpRowLabel
	_credits_icon = $OuterMargin/ModalPanel/ModalMargin/ModalVBox/BodyScroll/BodyVBox/BottomCardsHBox/LootCard/LootMargin/LootVBox/CreditsRowHBox/CreditsIcon
	_credits_breakdown_label = $OuterMargin/ModalPanel/ModalMargin/ModalVBox/BodyScroll/BodyVBox/BottomCardsHBox/LootCard/LootMargin/LootVBox/CreditsRowHBox/CreditsBreakdownLabel
	_resources_flow = $OuterMargin/ModalPanel/ModalMargin/ModalVBox/BodyScroll/BodyVBox/BottomCardsHBox/LootCard/LootMargin/LootVBox/ResourcesFlow
	_tech_header = $OuterMargin/ModalPanel/ModalMargin/ModalVBox/BodyScroll/BodyVBox/BottomCardsHBox/TechImpactCard/TechImpactMargin/TechImpactVBox/TechHeader
	_tech_list_vbox = $OuterMargin/ModalPanel/ModalMargin/ModalVBox/BodyScroll/BodyVBox/BottomCardsHBox/TechImpactCard/TechImpactMargin/TechImpactVBox/TechListVBox
	_impact_list_vbox = $OuterMargin/ModalPanel/ModalMargin/ModalVBox/BodyScroll/BodyVBox/BottomCardsHBox/TechImpactCard/TechImpactMargin/TechImpactVBox/ImpactListVBox
	_continue_button = $OuterMargin/ModalPanel/ModalMargin/ModalVBox/FooterHBox/ContinueButton
	_new_mission_button = $OuterMargin/ModalPanel/ModalMargin/ModalVBox/FooterHBox/NewMissionButton

	_continue_button.pressed.connect(_on_continue_pressed)
	_new_mission_button.pressed.connect(_on_new_mission_pressed)
	_locale_option.item_selected.connect(_on_locale_option_selected)

	var loc: Node = _get_loc()
	if loc != null and loc.has_signal("locale_changed") and not loc.is_connected("locale_changed", _on_locale_changed):
		loc.connect("locale_changed", _on_locale_changed)

	_setup_locale_selector()
	_style_chrome()
	_ui_initialized = true


func _exit_tree() -> void:
	var loc: Node = _get_loc()
	if loc != null and loc.has_signal("locale_changed") and loc.is_connected("locale_changed", _on_locale_changed):
		loc.disconnect("locale_changed", _on_locale_changed)


func display_summary(summary: Dictionary) -> void:
	_summary = summary.duplicate(true)
	visible = true
	_ensure_ui_initialized()
	_sync_locale_selector()
	_render_summary()


func get_displayed_summary() -> Dictionary:
	return _summary.duplicate(true)


func get_header_title_text() -> String:
	return _header_title.text if _header_title != null else ""


func set_new_mission_button_visible(visible_flag: bool) -> void:
	_ensure_ui_initialized()
	if _new_mission_button != null:
		_new_mission_button.visible = visible_flag


func _on_continue_pressed() -> void:
	_play_sfx("ui_confirm")
	continue_requested.emit()


func _on_new_mission_pressed() -> void:
	_play_sfx("ui_confirm")
	new_mission_requested.emit()


func _play_sfx(cue_id: String) -> void:
	var ml: MainLoop = Engine.get_main_loop()
	if ml is SceneTree:
		var am: Node = (ml as SceneTree).root.get_node_or_null("AudioManager")
		if am != null and am.has_method("play_sfx"):
			am.call("play_sfx", cue_id)


func _setup_locale_selector() -> void:
	_locale_option.clear()
	var loc: Node = _get_loc()
	if loc == null:
		return
	var locales: Array = loc.get("LOCALES") as Array
	for i: int in range(locales.size()):
		var code: String = str(locales[i])
		_locale_option.add_item(str(loc.call("get_locale_display_name", code)), i)
	_sync_locale_selector()


func _sync_locale_selector() -> void:
	var loc: Node = _get_loc()
	if loc == null:
		return
	var locales: Array = loc.get("LOCALES") as Array
	var active_code: String = str(loc.call("get_locale"))
	var idx: int = locales.find(active_code)
	if idx >= 0 and _locale_option.selected != idx:
		_locale_option.select(idx)


func _on_locale_option_selected(index: int) -> void:
	var loc: Node = _get_loc()
	if loc == null:
		return
	var locales: Array = loc.get("LOCALES") as Array
	if index >= 0 and index < locales.size():
		loc.call("set_locale", str(locales[index]))


func _on_locale_changed(_locale_code: String) -> void:
	if not _ui_initialized:
		return
	_sync_locale_selector()
	if not _summary.is_empty():
		_render_summary()


func _style_chrome() -> void:
	var credits_tex: Texture2D = AssetLibrary.get_resource_icon("credits")
	_credits_icon.texture = credits_tex
	_credits_icon.visible = (credits_tex != null)

	UiButtonStyler.style_button(
		_locale_option,
		COLOR_CARD_BG, COLOR_ACCENT_CYAN,
		COLOR_CARD_BG.lightened(0.08), Color(0.55, 0.94, 1.0),
		COLOR_CARD_BG.darkened(0.08), COLOR_ACCENT_GOLD,
		2, 8, 14.0, 8.0
	)
	UiButtonStyler.style_button(
		_continue_button,
		Color(0.12, 0.34, 0.56), COLOR_ACCENT_CYAN,
		Color(0.18, 0.44, 0.68), Color(0.55, 0.94, 1.0),
		Color(0.08, 0.26, 0.44), COLOR_ACCENT_GOLD,
		2, 8, 14.0, 8.0
	)
	UiButtonStyler.style_button(
		_new_mission_button,
		Color(0.14, 0.50, 0.34), COLOR_ACCENT_GREEN,
		Color(0.20, 0.60, 0.42), Color(0.68, 0.98, 0.72),
		Color(0.10, 0.38, 0.26), COLOR_ACCENT_GOLD,
		2, 8, 14.0, 8.0
	)


func _render_summary() -> void:
	_squad_section_header.text = _loc_t("debrief.section.squad")
	_loot_header.text = _loc_t("debrief.section.loot")
	_tech_header.text = _loc_t("debrief.section.tech_impact")
	_continue_button.text = _loc_t("debrief.button.continue")
	_new_mission_button.text = _loc_t("debrief.button.new_mission")

	_render_header_banner()
	_render_telemetry_bar()
	_render_squad_cards()
	_render_loot_and_resources()
	_render_tech_and_impact()


func _render_header_banner() -> void:
	var outcome_val: int = int(_summary.get("outcome", MissionSummary.Outcome.VICTORY))
	var tiles_cleared: int = int(_summary.get("tiles_cleared", 0))
	var xp_earned: int = int(_summary.get("xp_earned", 0))

	match outcome_val:
		MissionSummary.Outcome.VICTORY:
			_header_banner.add_theme_stylebox_override("panel", _make_flat_box(Color(0.07, 0.28, 0.22), COLOR_ACCENT_GREEN, 2, 10))
			_header_title.text = _loc_t("debrief.header.victory.title")
			_header_title.add_theme_color_override("font_color", COLOR_ACCENT_GREEN)
			_header_subtitle.text = _loc_tn("debrief.header.victory.subtitle_one", "debrief.header.victory.subtitle_many", tiles_cleared, {
				"count": tiles_cleared,
				"xp": xp_earned,
			})
		MissionSummary.Outcome.RETREAT:
			_header_banner.add_theme_stylebox_override("panel", _make_flat_box(Color(0.28, 0.20, 0.08), COLOR_ACCENT_GOLD, 2, 10))
			_header_title.text = _loc_t("debrief.header.retreat.title")
			_header_title.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
			_header_subtitle.text = _loc_tn("debrief.header.retreat.subtitle_one", "debrief.header.retreat.subtitle_many", tiles_cleared, {
				"count": tiles_cleared,
				"xp": xp_earned,
			})
		_:
			_header_banner.add_theme_stylebox_override("panel", _make_flat_box(Color(0.32, 0.10, 0.14), COLOR_ACCENT_RED, 2, 10))
			_header_title.text = _loc_t("debrief.header.squad_ko.title")
			_header_title.add_theme_color_override("font_color", Color(1.0, 0.62, 0.66))
			_header_subtitle.text = _loc_t("debrief.header.squad_ko.subtitle")


func _render_telemetry_bar() -> void:
	_clear_children(_telemetry_hbox)

	var cleared: int = int(_summary.get("tiles_cleared", 0))
	var total_tiles: int = int(_summary.get("total_non_start_tiles", 24))
	var attempts: int = int(_summary.get("total_attempts", 0))
	var accuracy: int = int(_summary.get("success_rate_pct", 0))
	var loot_cnt: int = int(_summary.get("loot_caches_cleared", 0))
	var charges_spent: int = int(_summary.get("total_consumables_spent", 0))

	var pills: Array[Dictionary] = [
		{
			"caption": _loc_t("debrief.telemetry.sectors_label"),
			"value": _loc_tn("debrief.telemetry.sectors_val_one", "debrief.telemetry.sectors_val_many", cleared, {
				"count": cleared,
				"total": total_tiles,
			}),
			"color": COLOR_ACCENT_CYAN,
		},
		{
			"caption": _loc_t("debrief.telemetry.accuracy_label"),
			"value": _loc_tn("debrief.telemetry.accuracy_val_one", "debrief.telemetry.accuracy_val_many", attempts, {
				"pct": accuracy,
				"count": attempts,
			}),
			"color": COLOR_ACCENT_GREEN if accuracy >= 70 else (COLOR_ACCENT_GOLD if accuracy >= 40 else COLOR_ACCENT_RED),
		},
		{
			"caption": _loc_t("debrief.telemetry.loot_label"),
			"value": _loc_tn("debrief.telemetry.loot_val_one", "debrief.telemetry.loot_val_many", loot_cnt, {"count": loot_cnt}),
			"color": COLOR_ACCENT_GOLD,
		},
		{
			"caption": _loc_t("debrief.telemetry.charges_label"),
			"value": _loc_tn("skill.charge_count_one", "skill.charge_count_many", charges_spent, {"count": charges_spent}, "consumable_charge"),
			"color": Color(0.68, 0.90, 1.0),
		},
	]

	for pill: Dictionary in pills:
		var box := VBoxContainer.new()
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_theme_constant_override("separation", 2)

		var cap := Label.new()
		cap.text = str(pill["caption"])
		cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cap.add_theme_font_size_override("font_size", 11)
		cap.add_theme_color_override("font_color", Color(0.68, 0.80, 0.92))
		box.add_child(cap)

		var val := Label.new()
		val.text = str(pill["value"])
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		val.add_theme_font_size_override("font_size", 14)
		val.add_theme_color_override("font_color", pill["color"] as Color)
		box.add_child(val)

		_telemetry_hbox.add_child(box)


func _render_squad_cards() -> void:
	_clear_children(_squad_cards_hbox)
	var mvp_id: String = str(_summary.get("mvp_soldier_id", ""))
	var stats_list: Array = _summary.get("soldier_stats", []) as Array

	for raw_st: Variant in stats_list:
		var st: Dictionary = raw_st as Dictionary
		var sid: String = str(st.get("id", ""))
		var role_id: String = str(st.get("role", "assault"))
		var gender: String = str(st.get("gender", "m"))
		var hp: int = int(st.get("hp", 0))
		var max_hp: int = maxi(1, int(st.get("max_hp", 10)))
		var status: String = str(st.get("status", "ready"))
		var is_ko: bool = (status == "knocked_out")
		var is_mvp: bool = (not mvp_id.is_empty() and sid == mvp_id)
		var role_color: Color = ROLE_COLORS.get(role_id, COLOR_ACCENT_CYAN)

		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var border_col: Color = COLOR_ACCENT_GOLD if is_mvp else (COLOR_ACCENT_RED if is_ko else role_color.lerp(COLOR_ACCENT_CYAN, 0.25))
		var card_bg: Color = Color(0.16, 0.10, 0.14) if is_ko else COLOR_CARD_BG
		card.add_theme_stylebox_override("panel", _make_flat_box(card_bg, border_col, 3 if is_mvp else 2, 10))

		var margin := MarginContainer.new()
		margin.add_theme_constant_override("margin_left", 10)
		margin.add_theme_constant_override("margin_right", 10)
		margin.add_theme_constant_override("margin_top", 10)
		margin.add_theme_constant_override("margin_bottom", 10)
		card.add_child(margin)

		var vbox := VBoxContainer.new()
		vbox.add_theme_constant_override("separation", 6)
		margin.add_child(vbox)

		# Top row: portrait + name/role/MVP
		var top_hbox := HBoxContainer.new()
		top_hbox.add_theme_constant_override("separation", 10)
		vbox.add_child(top_hbox)

		var portrait_tex: Texture2D = AssetLibrary.get_role_portrait(role_id)
		if portrait_tex != null:
			var portrait := TextureRect.new()
			portrait.texture = portrait_tex
			portrait.custom_minimum_size = Vector2(56, 56)
			portrait.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			if is_ko:
				portrait.modulate = Color(0.45, 0.45, 0.50, 0.60)
			top_hbox.add_child(portrait)

		var info_vbox := VBoxContainer.new()
		info_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info_vbox.add_theme_constant_override("separation", 2)
		top_hbox.add_child(info_vbox)

		var name_lbl := Label.new()
		name_lbl.text = str(st.get("name", sid))
		name_lbl.add_theme_font_size_override("font_size", 16)
		name_lbl.add_theme_color_override("font_color", Color(0.70, 0.70, 0.75) if is_ko else Color(1.0, 1.0, 1.0))
		info_vbox.add_child(name_lbl)

		var role_lbl := Label.new()
		role_lbl.text = _get_role_display(st)
		role_lbl.add_theme_font_size_override("font_size", 11)
		role_lbl.add_theme_color_override("font_color", role_color.lightened(0.30))
		info_vbox.add_child(role_lbl)

		if is_mvp:
			var mvp_lbl := Label.new()
			mvp_lbl.text = _loc_tg("debrief.badge.mvp", gender, {}, "badge")
			mvp_lbl.add_theme_font_size_override("font_size", 11)
			mvp_lbl.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
			info_vbox.add_child(mvp_lbl)

		# HP Bar row
		var hp_hbox := HBoxContainer.new()
		hp_hbox.add_theme_constant_override("separation", 6)
		vbox.add_child(hp_hbox)

		var hp_bar := ProgressBar.new()
		hp_bar.min_value = 0.0
		hp_bar.max_value = float(max_hp)
		hp_bar.value = float(hp)
		hp_bar.show_percentage = false
		hp_bar.custom_minimum_size = Vector2(0, 12)
		hp_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hp_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var hp_ratio: float = float(hp) / float(max_hp)
		var fill_col: Color = COLOR_ACCENT_GREEN if hp_ratio > 0.65 else (COLOR_ACCENT_GOLD if hp_ratio > 0.35 else COLOR_ACCENT_RED)
		hp_bar.add_theme_stylebox_override("background", _make_flat_box(Color(0.06, 0.11, 0.19), Color(0.22, 0.36, 0.52), 1, 4))
		hp_bar.add_theme_stylebox_override("fill", _make_flat_box(fill_col, fill_col.lightened(0.2), 0, 4))
		hp_hbox.add_child(hp_bar)

		var hp_lbl := Label.new()
		hp_lbl.text = _loc_t("squad.hp.ko", {"max_hp": max_hp}) if is_ko else _loc_t("squad.hp.active", {"hp": hp, "max_hp": max_hp})
		hp_lbl.add_theme_font_size_override("font_size", 11)
		hp_lbl.add_theme_color_override("font_color", Color(1.0, 0.45, 0.45) if is_ko else Color(0.92, 0.96, 1.0))
		hp_hbox.add_child(hp_lbl)

		# Gendered status badge (Ready / Wounded - Medbay / Knocked Out)
		var status_lbl := Label.new()
		var status_key: String = "debrief.status." + status
		status_lbl.text = _loc_tg(status_key, gender, {}, "soldier_status")
		status_lbl.add_theme_font_size_override("font_size", 12)
		status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		if status == "ready":
			status_lbl.add_theme_color_override("font_color", COLOR_ACCENT_GREEN)
		elif status == "wounded":
			status_lbl.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
		else:
			status_lbl.add_theme_color_override("font_color", Color(1.0, 0.52, 0.56))
		vbox.add_child(status_lbl)

		# Compact stats breakdown
		var stats_lbl := Label.new()
		var clears_cnt: int = int(st.get("clears", 0))
		var clears_text: String = _loc_tn("debrief.soldier.clears_one", "debrief.soldier.clears_many", clears_cnt, {"count": clears_cnt})
		stats_lbl.text = _loc_t("debrief.soldier.stats_line", {
			"clears_text": clears_text,
			"pct": int(st.get("success_rate_pct", 0)),
			"xp": int(st.get("xp_earned", 0)),
			"damage": int(st.get("damage_taken", 0)),
		})
		stats_lbl.add_theme_font_size_override("font_size", 11)
		stats_lbl.add_theme_color_override("font_color", Color(0.80, 0.88, 0.98))
		stats_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vbox.add_child(stats_lbl)

		_squad_cards_hbox.add_child(card)


func _render_loot_and_resources() -> void:
	var xp: int = int(_summary.get("xp_earned", 0))
	_xp_row_label.text = _loc_t("debrief.loot.xp_earned", {"xp": xp})

	var base_cr: int = int(_summary.get("base_credits_earned", 0))
	var dup_cr: int = int(_summary.get("duplicate_tech_credits_earned", 0))
	var total_cr: int = int(_summary.get("total_credits_earned", 0))
	if dup_cr > 0:
		_credits_breakdown_label.text = _loc_tn(
			"debrief.loot.credits_split_one",
			"debrief.loot.credits_split_many",
			total_cr,
			{"total": total_cr, "base": base_cr, "dup": dup_cr}
		)
	else:
		_credits_breakdown_label.text = _loc_tn(
			"debrief.loot.credits_total_one",
			"debrief.loot.credits_total_many",
			total_cr,
			{"count": total_cr}
		)

	_clear_children(_resources_flow)
	var resources: Dictionary = _summary.get("resources_earned", {}) as Dictionary
	if resources.is_empty():
		var none_lbl := Label.new()
		none_lbl.text = _loc_t("debrief.loot.no_resources")
		none_lbl.add_theme_font_size_override("font_size", 12)
		none_lbl.add_theme_color_override("font_color", Color(0.64, 0.74, 0.86))
		_resources_flow.add_child(none_lbl)
		return

	for res_id: String in MissionSummary.RESOURCE_IDS:
		var qty: int = int(resources.get(res_id, 0))
		if qty <= 0:
			continue
		var chip := PanelContainer.new()
		chip.add_theme_stylebox_override("panel", _make_flat_box(Color(0.06, 0.12, 0.21), Color(0.24, 0.44, 0.64), 1, 6))

		var cm := MarginContainer.new()
		cm.add_theme_constant_override("margin_left", 8)
		cm.add_theme_constant_override("margin_right", 8)
		cm.add_theme_constant_override("margin_top", 4)
		cm.add_theme_constant_override("margin_bottom", 4)
		chip.add_child(cm)

		var chbox := HBoxContainer.new()
		chbox.add_theme_constant_override("separation", 5)
		cm.add_child(chbox)

		var icon_tex: Texture2D = AssetLibrary.get_resource_icon(res_id)
		if icon_tex != null:
			var icon := TextureRect.new()
			icon.texture = icon_tex
			icon.custom_minimum_size = Vector2(20, 20)
			icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			chbox.add_child(icon)

		var lbl := Label.new()
		var res_name: String = _loc_t("term.resource." + res_id, {}, "resource")
		lbl.text = _loc_t("debrief.loot.resource_chip", {"name": res_name, "count": qty})
		lbl.add_theme_font_size_override("font_size", 12)
		lbl.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))
		chbox.add_child(lbl)

		_resources_flow.add_child(chip)


func _render_tech_and_impact() -> void:
	_clear_children(_tech_list_vbox)
	var discoveries: Array = _summary.get("alien_tech_discoveries", []) as Array
	if discoveries.is_empty():
		var no_tech := Label.new()
		no_tech.text = _loc_t("debrief.tech.none")
		no_tech.add_theme_font_size_override("font_size", 12)
		no_tech.add_theme_color_override("font_color", Color(0.64, 0.74, 0.86))
		_tech_list_vbox.add_child(no_tech)
	else:
		for raw_item: Variant in discoveries:
			var item: Dictionary = raw_item as Dictionary
			var item_id: String = str(item.get("item_id", ""))
			var item_name: String = _loc_data_str("alien_tech", item_id, "name", str(item.get("name", item_id)))
			var is_dup: bool = bool(item.get("is_duplicate", false))
			var lbl := Label.new()
			lbl.add_theme_font_size_override("font_size", 12)
			lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			if is_dup:
				var cr: int = int(item.get("credits_awarded", 0))
				lbl.text = _loc_tn("debrief.tech.duplicate_sold_one", "debrief.tech.duplicate_sold_many", cr, {
					"item": item_name,
					"count": cr,
				})
				lbl.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
			else:
				lbl.text = _loc_t("debrief.tech.new_unlock", {"item": item_name})
				lbl.add_theme_color_override("font_color", COLOR_ACCENT_MAGENTA.lightened(0.25))
			_tech_list_vbox.add_child(lbl)

	_clear_children(_impact_list_vbox)
	var visible_meters: Array = _summary.get("visible_impact_meters", []) as Array
	for raw_meter: Variant in visible_meters:
		var meter: Dictionary = raw_meter as Dictionary
		var mid: String = str(meter.get("id", ""))
		var delta: int = int(meter.get("delta", 0))
		var signed: String = ("+%d" % delta) if delta > 0 else str(delta)
		var m_lbl := Label.new()
		m_lbl.add_theme_font_size_override("font_size", 12)
		m_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		match mid:
			"alien_control":
				m_lbl.text = _loc_t("debrief.impact.meter_line", {
					"meter": _loc_t("term.mechanic.alien_control", {}, "mechanic"),
					"delta": signed,
				})
				m_lbl.add_theme_color_override("font_color", COLOR_ACCENT_GREEN if delta < 0 else COLOR_ACCENT_CYAN)
			"alien_exhaustion":
				m_lbl.text = _loc_t("debrief.impact.meter_line", {
					"meter": _loc_t("term.mechanic.war_exhaustion", {}, "mechanic"),
					"delta": signed,
				})
				m_lbl.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
			"diplomatic_trust":
				m_lbl.text = _loc_t("debrief.impact.meter_line", {
					"meter": _loc_t("term.mechanic.diplomatic_trust", {}, "mechanic"),
					"delta": signed,
				})
				m_lbl.add_theme_color_override("font_color", Color(0.75, 0.58, 1.0))
		_impact_list_vbox.add_child(m_lbl)

	if bool(_summary.get("et_completed_goal", false)):
		var et_lbl := Label.new()
		et_lbl.text = _loc_t("debrief.impact.et_completed_goal")
		et_lbl.add_theme_font_size_override("font_size", 12)
		et_lbl.add_theme_color_override("font_color", Color(1.0, 0.64, 0.45))
		et_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_impact_list_vbox.add_child(et_lbl)


func _get_role_display(st: Dictionary) -> String:
	var role_key: String = str(st.get("role_key", ""))
	if not role_key.is_empty():
		return _loc_t(role_key, {}, "role")
	var role_id: String = str(st.get("role", "assault"))
	return _loc_data_str("role", role_id, "name", role_id.capitalize())


func _clear_children(container: Node) -> void:
	while container.get_child_count() > 0:
		var child: Node = container.get_child(0)
		container.remove_child(child)
		child.queue_free()


func _get_loc() -> Node:
	var loop: MainLoop = Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root.get_node_or_null("Loc")
	return null


func _loc_t(key: String, params: Dictionary = {}, context: String = "") -> String:
	var loc: Node = _get_loc()
	if loc != null and loc.has_method("t"):
		return str(loc.call("t", key, params, context))
	return key


func _loc_tn(singular_key: String, plural_key: String, count: int, params: Dictionary = {}, context: String = "") -> String:
	var loc: Node = _get_loc()
	if loc != null and loc.has_method("tn"):
		return str(loc.call("tn", singular_key, plural_key, count, params, context))
	return singular_key


func _loc_tg(key: String, gender: String, params: Dictionary = {}, context: String = "") -> String:
	var loc: Node = _get_loc()
	if loc != null and loc.has_method("tg"):
		return str(loc.call("tg", key, gender, params, context))
	return key


func _loc_data_str(domain: String, record_id: String, field: String, fallback_wip: String) -> String:
	var loc: Node = _get_loc()
	if loc != null and loc.has_method("data_str"):
		return str(loc.call("data_str", domain, record_id, field, fallback_wip))
	return fallback_wip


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
