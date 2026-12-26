# res://scripts/base/base_building_screen.gd
# Dedicated Base Building Screen (UX Phase 3): active base summary, construction queue,
# 2-column completed buildings grid, base switcher, Globe base placement launcher, and
# new facility construction catalog with Shift-expandable tooltips.
class_name BaseBuildingScreen
extends Control

signal navigate_requested(screen_id: String, base_id: String)
signal build_new_base_requested
signal help_requested
signal options_requested

const COLOR_CARD_BG := Color(0.102, 0.184, 0.294)
const COLOR_ACTIVE_BG := Color(0.082, 0.295, 0.425)
const COLOR_ACCENT_CYAN := Color(0.000, 0.831, 1.000)
const COLOR_ACCENT_GOLD := Color(1.000, 0.820, 0.400)
const COLOR_ACCENT_GREEN := Color(0.478, 0.898, 0.510)
const COLOR_ACCENT_RED := Color(0.902, 0.224, 0.275)

const CONSTRUCT_ORDER: Array[String] = [
	"radar_array",
	"pilot_hangar",
	"medbay",
	"research_lab",
	"workshop",
	"training_gym",
	"advanced_medbay",
	"hyper_radar",
]

var _state: RunState
var _base_ops: BaseOpsManager
var _roster: RosterManager
var _selected_base_id: String = "base_hq"
var _ui_initialized: bool = false
var _construct_buttons: Dictionary = {}

var _nav_bar: ManagementNavBar
var _status_label: Label
var _header_title: Label
var _untouchable_badge: Label
var _summary_card: PanelContainer
var _base_name_label: Label
var _base_stats_label: Label
var _queue_header: Label
var _queue_vbox: VBoxContainer
var _completed_header: Label
var _completed_grid: GridContainer
var _bases_header: Label
var _bases_list_vbox: VBoxContainer
var _build_new_base_btn: Button
var _construct_header: Label
var _construct_vbox: VBoxContainer


func _ready() -> void:
	_ensure_ui_initialized()
	if _state != null:
		refresh_all()


func _ensure_ui_initialized() -> void:
	if _ui_initialized:
		return
	var root_vbox: VBoxContainer = $OuterMargin/RootVBox
	_nav_bar = root_vbox.get_node("NavBar") as ManagementNavBar
	_status_label = root_vbox.get_node("StatusLabel") as Label

	var lv: VBoxContainer = root_vbox.get_node("BodyHBox/LeftPanel/LeftMargin/LeftScroll/LeftVBox") as VBoxContainer
	_header_title = lv.get_node("HeaderHBox/HeaderTitle") as Label
	_untouchable_badge = lv.get_node("HeaderHBox/UntouchableBadge") as Label
	_summary_card = lv.get_node("BaseSummaryCard") as PanelContainer
	_base_name_label = lv.get_node("BaseSummaryCard/SummaryMargin/SummaryVBox/BaseNameLabel") as Label
	_base_stats_label = lv.get_node("BaseSummaryCard/SummaryMargin/SummaryVBox/BaseStatsLabel") as Label
	_queue_header = lv.get_node("QueueHeader") as Label
	_queue_vbox = lv.get_node("QueueVBox") as VBoxContainer
	_completed_header = lv.get_node("CompletedHeader") as Label
	_completed_grid = lv.get_node("CompletedGrid") as GridContainer

	var rv: VBoxContainer = root_vbox.get_node("BodyHBox/RightPanel/RightMargin/RightScroll/RightVBox") as VBoxContainer
	_bases_header = rv.get_node("BasesHeader") as Label
	_bases_list_vbox = rv.get_node("BasesListVBox") as VBoxContainer
	_build_new_base_btn = rv.get_node("BuildNewBaseButton") as Button
	_construct_header = rv.get_node("ConstructHeader") as Label
	_construct_vbox = rv.get_node("ConstructVBox") as VBoxContainer

	_nav_bar.navigate_requested.connect(func(sid: String) -> void: navigate_requested.emit(sid, _selected_base_id))
	_nav_bar.base_changed.connect(func(bid: String) -> void:
		_selected_base_id = bid
		refresh_all()
	)
	_nav_bar.help_requested.connect(func() -> void: help_requested.emit())
	_nav_bar.options_requested.connect(func() -> void: options_requested.emit())
	_build_new_base_btn.pressed.connect(func() -> void:
		_play_sfx("ui_click")
		build_new_base_requested.emit()
	)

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
	_status_label.visible = false
	refresh_all()


func has_open_modal() -> bool:
	return false


func get_header_title_text() -> String:
	_ensure_ui_initialized()
	return _header_title.text


func get_construct_button(facility_id: String) -> Button:
	_ensure_ui_initialized()
	return _construct_buttons.get(facility_id, null) as Button


func get_tutorial_spotlight(target_id: String) -> Control:
	_ensure_ui_initialized()
	match target_id:
		"tabs":
			return _nav_bar
		"buildings_panel":
			return $OuterMargin/RootVBox/BodyHBox
		_:
			return null


func refresh_all() -> void:
	_ensure_ui_initialized()
	if _state == null or _base_ops == null:
		return
	var base: Dictionary = _state.get_base(_selected_base_id)
	if base.is_empty() and not _state.bases.is_empty():
		base = _state.bases[0]
		_selected_base_id = str(base.get("id", "base_hq"))
	_nav_bar.setup(_state, "buildings", _selected_base_id)

	_header_title.text = _t("bld.header.title")
	_untouchable_badge.text = _t("bld.badge.untouchable")
	_queue_header.text = _t("bld.header.under_construction")
	_completed_header.text = _t("bld.header.completed")
	_bases_header.text = _t("bld.header.owned_bases", {"count": _state.bases.size()})
	_build_new_base_btn.text = _t("bld.button.build_new_base", {
		"credits": RunState.NEW_BASE_CREDITS_COST,
		"steelite": RunState.NEW_BASE_STEELITE_COST,
	})
	_construct_header.text = _t("bld.header.construct")
	_summary_card.add_theme_stylebox_override("panel", _make_box(COLOR_CARD_BG, COLOR_ACCENT_CYAN, 2, 10))

	if not base.is_empty():
		var bname: String = _get_base_display_name(base)
		var cont: String = _t("geoscape.continent." + str(base.get("continent_id", "europe")), {}, "continent")
		_base_name_label.text = _t("bld.summary.name_line", {"name": bname, "continent": cont})
		var radar_rng: float = _state.get_base_radar_range(base)
		var facs: Array = base.get("facilities", []) as Array
		var s_cap: int = RunState.SOLDIERS_PER_QUARTERS if facs.has("soldier_quarters") else 0
		var p_cap: int = RunState.PILOTS_PER_HANGAR if facs.has("pilot_hangar") else 0
		var sci_cap: int = RunState.SCIENTISTS_PER_LAB if facs.has("research_lab") else 0
		var tech_cap: int = RunState.TECHNICIANS_PER_WORKSHOP if facs.has("workshop") else 0
		_base_stats_label.text = _t("bld.summary.stats", {
			"radar": int(round(radar_rng * 100.0)),
			"soldiers": s_cap,
			"pilots": p_cap,
			"scientists": sci_cap,
			"technicians": tech_cap,
		})
		_rebuild_queue(base)
		_rebuild_completed_grid(base)
	_rebuild_bases_list()
	_rebuild_construct_list(base)


func _rebuild_queue(base: Dictionary) -> void:
	_clear_children(_queue_vbox)
	var queue: Array = base.get("facility_queue", []) as Array
	if queue.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = _t("bld.queue.empty")
		empty_lbl.add_theme_color_override("font_color", Color(0.68, 0.80, 0.92))
		empty_lbl.add_theme_font_size_override("font_size", 13)
		_queue_vbox.add_child(empty_lbl)
		return

	for raw_item: Variant in queue:
		var q: Dictionary = raw_item as Dictionary
		var fid: String = str(q.get("facility_id", ""))
		var rem_h: float = maxf(0.0, float(q.get("hours_remaining", 0.0)))
		var tot_h: float = maxf(1.0, float(q.get("total_hours", 12.0)))
		var done_h: float = clampf(tot_h - rem_h, 0.0, tot_h)

		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", _make_box(COLOR_CARD_BG, COLOR_ACCENT_GOLD, 2, 8))
		var margin := MarginContainer.new()
		margin.add_theme_constant_override("margin_left", 10)
		margin.add_theme_constant_override("margin_top", 8)
		margin.add_theme_constant_override("margin_right", 10)
		margin.add_theme_constant_override("margin_bottom", 8)
		var vbox := VBoxContainer.new()
		vbox.add_theme_constant_override("separation", 4)

		var row := HBoxContainer.new()
		var nlbl := Label.new()
		nlbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nlbl.text = _t("geoscape.facility." + fid, {}, "facility")
		nlbl.add_theme_font_size_override("font_size", 14)
		nlbl.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
		var hlbl := Label.new()
		hlbl.text = _t("bld.queue.hours_left", {"hours": int(ceil(rem_h))})
		hlbl.add_theme_font_size_override("font_size", 12)
		row.add_child(nlbl)
		row.add_child(hlbl)

		var bar := ProgressBar.new()
		bar.custom_minimum_size = Vector2(0, 12)
		bar.min_value = 0.0
		bar.max_value = tot_h
		bar.value = done_h
		bar.show_percentage = false
		bar.add_theme_stylebox_override("fill", _make_box(COLOR_ACCENT_GOLD, COLOR_ACCENT_GOLD.lightened(0.2), 0, 4))
		bar.add_theme_stylebox_override("background", _make_box(Color(0.05, 0.10, 0.18), Color(0.24, 0.36, 0.52), 1, 4))

		vbox.add_child(row)
		vbox.add_child(bar)
		margin.add_child(vbox)
		card.add_child(margin)
		_queue_vbox.add_child(card)


func _rebuild_completed_grid(base: Dictionary) -> void:
	_clear_children(_completed_grid)
	var facs: Array = base.get("facilities", []) as Array
	var tm: Node = _get_tooltip_manager()
	for raw_fid: Variant in facs:
		var fid: String = str(raw_fid)
		var card := PanelContainer.new()
		card.mouse_filter = Control.MOUSE_FILTER_PASS
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.add_theme_stylebox_override("panel", _make_box(COLOR_CARD_BG, COLOR_ACCENT_GREEN, 1, 8))
		var margin := MarginContainer.new()
		margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		margin.add_theme_constant_override("margin_left", 12)
		margin.add_theme_constant_override("margin_top", 10)
		margin.add_theme_constant_override("margin_right", 12)
		margin.add_theme_constant_override("margin_bottom", 10)
		var vbox := VBoxContainer.new()
		vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vbox.add_theme_constant_override("separation", 4)

		var title_lbl := Label.new()
		title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		title_lbl.text = _t("geoscape.facility." + fid, {}, "facility")
		title_lbl.add_theme_font_size_override("font_size", 15)
		title_lbl.add_theme_color_override("font_color", Color(0.95, 0.98, 1.0))

		var bonus_lbl := Label.new()
		bonus_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bonus_lbl.text = _t("bld.facility_bonus." + fid)
		bonus_lbl.add_theme_font_size_override("font_size", 12)
		bonus_lbl.add_theme_color_override("font_color", COLOR_ACCENT_GREEN)
		bonus_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

		vbox.add_child(title_lbl)
		vbox.add_child(bonus_lbl)
		margin.add_child(vbox)
		card.add_child(margin)

		if tm != null and tm.has_method("bind_control"):
			tm.call("bind_control", card, func() -> Dictionary:
				return {
					"title": _t("geoscape.facility." + fid, {}, "facility"),
					"summary": _t("bld.facility_bonus." + fid),
					"details": _t("bld.facility_details." + fid),
					"accent_color": COLOR_ACCENT_GREEN,
				}
			)
		_completed_grid.add_child(card)


func _rebuild_bases_list() -> void:
	_clear_children(_bases_list_vbox)
	for b: Dictionary in _state.bases:
		var bid: String = str(b.get("id", ""))
		var is_sel: bool = (bid == _selected_base_id)
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(0, 44)
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var bname: String = _get_base_display_name(b)
		var cont: String = _t("geoscape.continent." + str(b.get("continent_id", "europe")), {}, "continent")
		var f_cnt: int = (b.get("facilities", []) as Array).size()
		btn.text = _t("bld.base_item", {"name": bname, "continent": cont, "count": f_cnt})
		var bg: Color = COLOR_ACTIVE_BG if is_sel else COLOR_CARD_BG
		var bd: Color = COLOR_ACCENT_CYAN if is_sel else Color(0.24, 0.38, 0.54, 0.7)
		UiButtonStyler.style_card_button(btn, bg, bd, is_sel, 8, 12.0, 6.0)
		btn.pressed.connect(func() -> void:
			_selected_base_id = bid
			_play_sfx("ui_click")
			refresh_all()
		)
		_bases_list_vbox.add_child(btn)


func _rebuild_construct_list(base: Dictionary) -> void:
	_clear_children(_construct_vbox)
	_construct_buttons.clear()
	if base.is_empty():
		return
	var facs: Array = base.get("facilities", []) as Array
	var queue: Array = base.get("facility_queue", []) as Array
	var queued_ids: Array[String] = []
	for raw_q: Variant in queue:
		queued_ids.append(str((raw_q as Dictionary).get("facility_id", "")))
	var tm: Node = _get_tooltip_manager()

	for fid: String in CONSTRUCT_ORDER:
		var is_built: bool = facs.has(fid)
		var is_queued: bool = queued_ids.has(fid)
		var check: Dictionary = _base_ops.can_build_facility(_state, _selected_base_id, fid)
		var can_build: bool = bool(check.get("ok", false))
		var cost: Dictionary = _base_ops.get_facility_cost(_state, fid)
		var req_tech: String = str(cost.get("required_tech", ""))
		var tech_missing: bool = (not req_tech.is_empty() and not _state.researched_tech_ids.has(req_tech))

		var card := PanelContainer.new()
		card.mouse_filter = Control.MOUSE_FILTER_PASS
		var bd_col: Color = COLOR_ACCENT_GREEN if is_built else (COLOR_ACCENT_GOLD if is_queued else (COLOR_ACCENT_CYAN if can_build else Color(0.28, 0.36, 0.46)))
		card.add_theme_stylebox_override("panel", _make_box(COLOR_CARD_BG, bd_col, 1, 8))
		var margin := MarginContainer.new()
		margin.add_theme_constant_override("margin_left", 10)
		margin.add_theme_constant_override("margin_top", 8)
		margin.add_theme_constant_override("margin_right", 10)
		margin.add_theme_constant_override("margin_bottom", 8)
		var vbox := VBoxContainer.new()
		vbox.add_theme_constant_override("separation", 4)

		var nlbl := Label.new()
		nlbl.text = _t("geoscape.facility." + fid, {}, "facility")
		nlbl.add_theme_font_size_override("font_size", 14)
		nlbl.add_theme_color_override("font_color", Color(0.95, 0.98, 1.0))

		var blbl := Label.new()
		blbl.text = _t("bld.facility_bonus." + fid)
		blbl.add_theme_font_size_override("font_size", 11)
		blbl.add_theme_color_override("font_color", Color(0.76, 0.88, 0.98))
		blbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

		var cost_lbl := Label.new()
		cost_lbl.text = _format_facility_cost(cost)
		cost_lbl.add_theme_font_size_override("font_size", 11)
		cost_lbl.add_theme_color_override("font_color", COLOR_ACCENT_GOLD if not is_built else COLOR_ACCENT_GREEN)
		cost_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

		vbox.add_child(nlbl)
		vbox.add_child(blbl)
		vbox.add_child(cost_lbl)

		if tech_missing:
			var tlbl := Label.new()
			tlbl.text = _t("bld.requires_tech", {"tech": _data_str("technology", req_tech, "name", req_tech)})
			tlbl.add_theme_font_size_override("font_size", 11)
			tlbl.add_theme_color_override("font_color", COLOR_ACCENT_RED)
			vbox.add_child(tlbl)

		var btn := Button.new()
		btn.custom_minimum_size = Vector2(0, 32)
		if is_built:
			btn.text = _t("bld.button.built")
			btn.disabled = true
		elif is_queued:
			btn.text = _t("bld.button.building")
			btn.disabled = true
		else:
			btn.text = _t("bld.button.construct")
			btn.disabled = not can_build
			btn.pressed.connect(_on_construct_pressed.bind(fid))
		_construct_buttons[fid] = btn
		vbox.add_child(btn)

		margin.add_child(vbox)
		card.add_child(margin)
		if tm != null and tm.has_method("bind_control"):
			tm.call("bind_control", card, func() -> Dictionary:
				return {
					"title": _t("geoscape.facility." + fid, {}, "facility"),
					"summary": _t("bld.facility_bonus." + fid),
					"details": _t("bld.facility_details." + fid),
					"accent_color": bd_col,
				}
			)
		_construct_vbox.add_child(card)


func _on_construct_pressed(facility_id: String) -> void:
	var res: Dictionary = _base_ops.start_facility_construction(_state, _selected_base_id, facility_id)
	if not bool(res.get("ok", false)):
		_play_sfx("ui_cancel")
		_show_status(_t(str(res.get("reason_key", "geoscape.error.invalid_facility"))), COLOR_ACCENT_RED)
		return
	_play_sfx("ui_confirm")
	_show_status(_t("bld.status.started", {
		"facility": _t("geoscape.facility." + facility_id, {}, "facility"),
		"hours": int(round(float(res.get("hours", 12.0)))),
	}), COLOR_ACCENT_GREEN)
	refresh_all()


func _format_facility_cost(cost: Dictionary) -> String:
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
	var hrs: int = int(round(float(cost.get("hours", 0.0))))
	if hrs > 0:
		parts.append(_t("base.cost.hours_part", {"hours": hrs}))
	return " | ".join(parts)


func _get_base_display_name(b: Dictionary) -> String:
	var nk: String = str(b.get("name_key", ""))
	if not nk.is_empty():
		return _t(nk, {"num": int(b.get("name_num", 2))})
	return str(b.get("name", ""))


func _show_status(msg: String, col: Color) -> void:
	_status_label.text = msg
	_status_label.add_theme_color_override("font_color", col)
	_status_label.visible = true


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


func _data_str(kind: String, id: String, field: String, fallback: String) -> String:
	var loc: Node = _get_loc()
	if loc != null and loc.has_method("data_str"):
		return str(loc.call("data_str", kind, id, field, fallback))
	return fallback
