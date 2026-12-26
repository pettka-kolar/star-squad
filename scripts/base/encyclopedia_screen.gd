# res://scripts/base/encyclopedia_screen.gd
# Star-Pedia Encyclopedia Screen (UX Phase 3): illustrated dossier view + category index
# with strict zero-spoiler masking for hidden technologies.
class_name EncyclopediaScreen
extends Control

signal navigate_requested(screen_id: String, base_id: String)
signal help_requested
signal options_requested

const COLOR_CARD_BG := Color(0.102, 0.184, 0.294)
const COLOR_ACTIVE_BG := Color(0.082, 0.295, 0.425)
const COLOR_ACCENT_CYAN := Color(0.000, 0.831, 1.000)
const COLOR_ACCENT_GOLD := Color(1.000, 0.820, 0.400)
const COLOR_ACCENT_GREEN := Color(0.478, 0.898, 0.510)
const COLOR_ACCENT_PURPLE := Color(0.608, 0.365, 0.898)

var _state: RunState
var _base_ops: BaseOpsManager
var _roster: RosterManager
var _builder: EncyclopediaBuilder
var _selected_base_id: String = "base_hq"
var _selected_category: String = "equipment"
var _selected_entry_id: String = ""
var _unlocked_only: bool = false
var _entries: Array[Dictionary] = []
var _cat_buttons: Dictionary = {}
var _ui_initialized: bool = false

var _nav_bar: ManagementNavBar
var _header_title: Label
var _dossier_card: PanelContainer
var _entry_icon: TextureRect
var _entry_title: Label
var _entry_badges: Label
var _entry_lore: Label
var _stats_vbox: VBoxContainer
var _cat_grid: GridContainer
var _unlocked_check: CheckButton
var _entries_vbox: VBoxContainer
var _classified_badge: Label


func _ready() -> void:
	_ensure_ui_initialized()
	if _state != null:
		refresh_all()


func _ensure_ui_initialized() -> void:
	if _ui_initialized:
		return
	var root_vbox: VBoxContainer = $OuterMargin/RootVBox
	_nav_bar = root_vbox.get_node("NavBar") as ManagementNavBar

	var lv: VBoxContainer = root_vbox.get_node("BodyHBox/LeftPanel/LeftMargin/LeftScroll/LeftVBox") as VBoxContainer
	_header_title = lv.get_node("HeaderTitle") as Label
	_dossier_card = lv.get_node("DossierCard") as PanelContainer
	_entry_icon = lv.get_node("DossierCard/DossierMargin/DossierVBox/TopHBox/EntryIcon") as TextureRect
	_entry_title = lv.get_node("DossierCard/DossierMargin/DossierVBox/TopHBox/MetaVBox/EntryTitle") as Label
	_entry_badges = lv.get_node("DossierCard/DossierMargin/DossierVBox/TopHBox/MetaVBox/EntryBadges") as Label
	_entry_lore = lv.get_node("DossierCard/DossierMargin/DossierVBox/EntryLore") as Label
	_stats_vbox = lv.get_node("DossierCard/DossierMargin/DossierVBox/StatsVBox") as VBoxContainer

	var rv: VBoxContainer = root_vbox.get_node("BodyHBox/RightPanel/RightMargin/RightVBox") as VBoxContainer
	_cat_grid = rv.get_node("CatHBox") as GridContainer
	_unlocked_check = rv.get_node("UnlockedOnlyCheck") as CheckButton
	_entries_vbox = rv.get_node("EntriesScroll/EntriesVBox") as VBoxContainer
	_classified_badge = rv.get_node("ClassifiedBadge") as Label

	_nav_bar.navigate_requested.connect(func(sid: String) -> void: navigate_requested.emit(sid, _selected_base_id))
	_nav_bar.base_changed.connect(func(bid: String) -> void:
		_selected_base_id = bid
		refresh_all()
	)
	_nav_bar.help_requested.connect(func() -> void: help_requested.emit())
	_nav_bar.options_requested.connect(func() -> void: options_requested.emit())
	_unlocked_check.toggled.connect(func(pressed: bool) -> void:
		_unlocked_only = pressed
		_play_sfx("ui_click")
		refresh_all()
	)

	_clear_children(_cat_grid)
	_cat_buttons.clear()
	for cat: String in EncyclopediaBuilder.CATEGORIES:
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(0, 34)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(func() -> void:
			_play_sfx("ui_click")
			select_category(cat)
		)
		_cat_grid.add_child(btn)
		_cat_buttons[cat] = btn

	var loc: Node = _get_loc()
	if loc != null and loc.has_signal("locale_changed") and not loc.is_connected("locale_changed", _on_locale_changed):
		loc.connect("locale_changed", _on_locale_changed)

	_ui_initialized = true


func _exit_tree() -> void:
	var loc: Node = _get_loc()
	if loc != null and loc.has_signal("locale_changed") and loc.is_connected("locale_changed", _on_locale_changed):
		loc.disconnect("locale_changed", _on_locale_changed)


func setup_screen(
	run_state: RunState,
	base_ops: BaseOpsManager,
	roster_mgr: RosterManager,
	selected_base_id: String = "base_hq"
) -> void:
	_ensure_ui_initialized()
	_state = run_state
	_base_ops = base_ops
	_roster = roster_mgr
	_selected_base_id = selected_base_id
	var gd: Node = _get_game_data()
	_builder = EncyclopediaBuilder.new(gd)
	refresh_all()


func has_open_modal() -> bool:
	return false


func select_category(cat: String) -> void:
	_ensure_ui_initialized()
	if not EncyclopediaBuilder.CATEGORIES.has(cat):
		return
	_selected_category = cat
	_selected_entry_id = ""
	refresh_all()


func select_entry(entry_id: String) -> void:
	_ensure_ui_initialized()
	_selected_entry_id = entry_id
	_refresh_dossier()
	_refresh_entry_list_highlights()


func get_header_title_text() -> String:
	_ensure_ui_initialized()
	return _header_title.text


func get_current_entry_icon() -> Texture2D:
	_ensure_ui_initialized()
	return _entry_icon.texture


func get_tutorial_spotlight(target_id: String) -> Control:
	_ensure_ui_initialized()
	match target_id:
		"tabs":
			return _nav_bar
		"buildings_panel", "encyclopedia_panel":
			return $OuterMargin/RootVBox/BodyHBox
		_:
			return null


func refresh_all() -> void:
	_ensure_ui_initialized()
	if _state == null or _builder == null:
		return
	_nav_bar.setup(_state, "encyclopedia", _selected_base_id)
	_header_title.text = _t("pedia.header.title")
	_unlocked_check.text = _t("pedia.filter.unlocked_only")
	_dossier_card.add_theme_stylebox_override("panel", _make_box(COLOR_CARD_BG, COLOR_ACCENT_CYAN, 2, 10))

	for cat: String in EncyclopediaBuilder.CATEGORIES:
		var btn: Button = _cat_buttons.get(cat, null) as Button
		if btn == null:
			continue
		btn.text = _t("pedia.cat." + cat)
		var active: bool = (cat == _selected_category)
		UiButtonStyler.style_chip(btn, active, COLOR_ACCENT_CYAN, 12.0, 5.0)

	var all_entries: Array[Dictionary] = _builder.build_entries(_selected_category, _state)
	_entries.clear()
	for e: Dictionary in all_entries:
		if _unlocked_only and not bool(e.get("unlocked", false)):
			continue
		_entries.append(e)

	if _selected_entry_id.is_empty() and not _entries.is_empty():
		_selected_entry_id = str(_entries[0].get("id", ""))
	elif not _has_entry(_selected_entry_id) and not _entries.is_empty():
		_selected_entry_id = str(_entries[0].get("id", ""))

	_rebuild_entry_list()
	_refresh_dossier()

	var hidden_cnt: int = _builder.get_classified_tech_count(_state)
	_classified_badge.visible = (_selected_category == "technologies" and hidden_cnt > 0)
	if _classified_badge.visible:
		_classified_badge.text = _tn("pedia.classified.one", "pedia.classified.many", hidden_cnt, {"count": hidden_cnt})


func _rebuild_entry_list() -> void:
	_clear_children(_entries_vbox)
	if _entries.is_empty():
		var lbl := Label.new()
		lbl.text = _t("pedia.empty")
		lbl.add_theme_color_override("font_color", Color(0.7, 0.82, 0.94))
		_entries_vbox.add_child(lbl)
		return

	for e: Dictionary in _entries:
		var eid: String = str(e.get("id", ""))
		var is_sel: bool = (eid == _selected_entry_id)
		var is_unl: bool = bool(e.get("unlocked", false))
		var btn := Button.new()
		btn.set_meta("entry_id", eid)
		btn.custom_minimum_size = Vector2(0, 38)
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.text = _get_entry_title(e)
		btn.icon = _get_entry_icon(e)
		btn.expand_icon = true
		btn.add_theme_constant_override("icon_max_width", 26)
		btn.add_theme_color_override("font_color", Color(0.95, 0.98, 1.0) if is_unl else Color(0.68, 0.78, 0.88))
		UiButtonStyler.style_card_button(btn, COLOR_ACTIVE_BG if is_sel else COLOR_CARD_BG, COLOR_ACCENT_CYAN if is_sel else Color(0.24, 0.38, 0.54, 0.7), is_sel, 6, 12.0, 6.0)
		btn.pressed.connect(func() -> void:
			_play_sfx("ui_click")
			select_entry(eid)
		)
		_entries_vbox.add_child(btn)


func _refresh_entry_list_highlights() -> void:
	for child: Node in _entries_vbox.get_children():
		if not (child is Button):
			continue
		var btn: Button = child as Button
		var is_sel: bool = (str(btn.get_meta("entry_id", "")) == _selected_entry_id)
		UiButtonStyler.style_card_button(btn, COLOR_ACTIVE_BG if is_sel else COLOR_CARD_BG, COLOR_ACCENT_CYAN if is_sel else Color(0.24, 0.38, 0.54, 0.7), is_sel, 6, 12.0, 6.0)


func _refresh_dossier() -> void:
	_clear_children(_stats_vbox)
	var entry: Dictionary = _find_entry(_selected_entry_id)
	if entry.is_empty():
		_entry_icon.texture = null
		_entry_title.text = _t("pedia.empty")
		_entry_badges.text = ""
		_entry_lore.text = ""
		return

	_entry_icon.texture = _get_entry_icon(entry)
	_entry_title.text = _get_entry_title(entry)
	var status_txt: String = _t(str(entry.get("status_key", "pedia.status.locked")))
	var sub_txt: String = str(entry.get("sub_category", ""))
	var sub_label: String = _t("pedia.subcat." + sub_txt) if not sub_txt.is_empty() else ""
	_entry_badges.text = _t("pedia.dossier.meta", {"category": sub_label, "status": status_txt})
	_entry_lore.text = _get_entry_desc(entry)

	var stats: Array = entry.get("stats", []) as Array
	if not stats.is_empty():
		var slbl := Label.new()
		slbl.text = _t("pedia.dossier.stats", {"stats": " · ".join(stats)})
		slbl.add_theme_font_size_override("font_size", 14)
		slbl.add_theme_color_override("font_color", COLOR_ACCENT_GREEN)
		slbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_stats_vbox.add_child(slbl)

	if entry.has("complexity"):
		var clbl := Label.new()
		clbl.text = _t("pedia.dossier.complexity", {"value": int(entry["complexity"])})
		clbl.add_theme_font_size_override("font_size", 14)
		clbl.add_theme_color_override("font_color", COLOR_ACCENT_CYAN)
		clbl.mouse_filter = Control.MOUSE_FILTER_PASS
		var tm: Node = _get_tooltip_manager()
		if tm != null and tm.has_method("bind_control"):
			tm.call("bind_control", clbl, func() -> Dictionary:
				return {
					"title": _get_entry_title(entry),
					"summary": _t("pedia.dossier.complexity", {"value": int(entry["complexity"])}),
					"details": _t("res.formula.tooltip_details"),
					"accent_color": COLOR_ACCENT_CYAN,
				}
			)
		_stats_vbox.add_child(clbl)

	var cost: Dictionary = entry.get("cost", {}) as Dictionary
	if not cost.is_empty():
		var parts: Array[String] = []
		var cr: int = int(cost.get("credits", 0))
		if cr > 0:
			parts.append(_t("base.cost.credits_part", {"amount": cr}))
		for res_id: String in RunState.RESOURCE_IDS:
			var amt: int = int(cost.get(res_id, 0))
			if amt > 0:
				parts.append(_t("base.cost.resource_part", {
					"name": _t("term.resource." + res_id, {}, "resource"),
					"amount": amt,
				}))
		if not parts.is_empty():
			var cost_lbl := Label.new()
			cost_lbl.text = _t("pedia.dossier.cost", {"cost": " | ".join(parts)})
			cost_lbl.add_theme_font_size_override("font_size", 13)
			cost_lbl.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
			cost_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_stats_vbox.add_child(cost_lbl)

	if entry.has("details_key"):
		var dlbl := Label.new()
		dlbl.text = _t(str(entry["details_key"]))
		dlbl.add_theme_font_size_override("font_size", 13)
		dlbl.add_theme_color_override("font_color", Color(0.76, 0.88, 0.98))
		dlbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_stats_vbox.add_child(dlbl)

	var unlocks: Array = entry.get("unlock_items", []) as Array
	if not unlocks.is_empty():
		var gd: Node = _get_game_data()
		var loc_unlocks: Array[String] = []
		for raw_u: Variant in unlocks:
			var uid: String = str(raw_u)
			if gd != null and gd.has_method("get_manufacturable"):
				var m_def: Dictionary = gd.call("get_manufacturable", uid) as Dictionary
				if not m_def.is_empty():
					loc_unlocks.append(_data_str("manufacturable", uid, "name", str(m_def.get("name", uid))))
					continue
			loc_unlocks.append(uid)
		var ulbl := Label.new()
		ulbl.text = _t("pedia.dossier.unlocks", {"items": ", ".join(loc_unlocks)})
		ulbl.add_theme_font_size_override("font_size", 13)
		ulbl.add_theme_color_override("font_color", COLOR_ACCENT_PURPLE)
		ulbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_stats_vbox.add_child(ulbl)


func _get_entry_title(entry: Dictionary) -> String:
	if entry.has("name_key"):
		return _t(str(entry["name_key"]), {}, str(entry.get("name_ctx", "")))
	var cat: String = str(entry.get("category", ""))
	var eid: String = str(entry.get("id", ""))
	var fallback: String = str(entry.get("name", eid))
	if entry.has("hull_id"):
		return _data_str("interceptor_hull", eid, "name", fallback)
	if entry.has("ufo_class_id"):
		return _data_str("ufo_class", eid, "name", fallback)
	if entry.has("skill_id"):
		return _data_str("skill", eid, "name", fallback)
	if entry.has("pilot_skill_id"):
		return _data_str("pilot_skill", eid, "name", fallback)
	if cat == "equipment" or (cat == "interceptors" and entry.has("raw")):
		return _data_str("manufacturable", eid, "name", fallback)
	if cat == "technologies":
		return _data_str("technology", eid, "name", fallback)
	return fallback


func _get_entry_desc(entry: Dictionary) -> String:
	if entry.has("desc_key"):
		return _t(str(entry["desc_key"]))
	var cat: String = str(entry.get("category", ""))
	var eid: String = str(entry.get("id", ""))
	var fallback: String = str(entry.get("description", ""))
	if entry.has("hull_id"):
		return _data_str("interceptor_hull", eid, "description", fallback)
	if entry.has("ufo_class_id"):
		return _data_str("ufo_class", eid, "description", fallback)
	if entry.has("skill_id"):
		return _data_str("skill", eid, "description", fallback)
	if entry.has("pilot_skill_id"):
		return _data_str("pilot_skill", eid, "description", fallback)
	if cat == "equipment" or (cat == "interceptors" and entry.has("raw")):
		return _data_str("manufacturable", eid, "description", fallback)
	if cat == "technologies":
		return _data_str("technology", eid, "description", fallback)
	return fallback


func _get_entry_icon(entry: Dictionary) -> Texture2D:
	var cat: String = str(entry.get("category", ""))
	if entry.has("hull_id"):
		return AssetLibrary.get_interceptor_icon(str(entry["hull_id"]))
	if entry.has("ufo_class_id"):
		return AssetLibrary.get_ufo_icon(str(entry["ufo_class_id"]))
	if entry.has("skill_id"):
		return AssetLibrary.get_skill_icon(str(entry["skill_id"]))
	if entry.has("pilot_skill_id"):
		return AssetLibrary.get_skill_icon(str(entry["pilot_skill_id"]))
	if cat == "equipment" or (cat == "interceptors" and entry.has("raw")):
		return AssetLibrary.get_manufacturable_icon(str(entry.get("id", "")), entry.get("raw", {}) as Dictionary)
	if cat == "technologies":
		return AssetLibrary.get_technology_icon(str(entry.get("id", "")))
	if cat == "buildings":
		return AssetLibrary.get_building_icon(str(entry.get("id", "")))
	if cat == "interceptors":
		return AssetLibrary.get_geoscape_icon("fighter")
	return null


func _has_entry(eid: String) -> bool:
	return not _find_entry(eid).is_empty()


func _find_entry(eid: String) -> Dictionary:
	for e: Dictionary in _entries:
		if str(e.get("id", "")) == eid:
			return e
	return {}


func _on_locale_changed(_code: String) -> void:
	refresh_all()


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


func _clear_children(container: Node) -> void:
	while container.get_child_count() > 0:
		var child: Node = container.get_child(0)
		container.remove_child(child)
		child.queue_free()


func _get_tooltip_manager() -> Node:
	var ml: MainLoop = Engine.get_main_loop()
	if ml is SceneTree:
		return (ml as SceneTree).root.get_node_or_null("TooltipManager")
	return null


func _get_game_data() -> Node:
	var ml: MainLoop = Engine.get_main_loop()
	if ml is SceneTree:
		return (ml as SceneTree).root.get_node_or_null("GameData")
	return null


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
	if loc != null and loc.has_method("t"):
		return str(loc.call("t", key, params, ctx))
	return key


func _tn(singular_key: String, plural_key: String, count: int, params: Dictionary = {}, ctx: String = "") -> String:
	var loc: Node = _get_loc()
	if loc != null and loc.has_method("tn"):
		return str(loc.call("tn", singular_key, plural_key, count, params, ctx))
	return singular_key


func _data_str(kind: String, id: String, field: String, fallback: String) -> String:
	var loc: Node = _get_loc()
	if loc != null and loc.has_method("data_str"):
		return str(loc.call("data_str", kind, id, field, fallback))
	return fallback
