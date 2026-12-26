# res://scripts/base/research_screen.gd
# Dedicated Research Screen (UX Phase 3) with parallel active project cards,
# Scientist allocation, Shift-expandable breakthrough formula tooltips,
# binary Alien Tech collection checklist, and completed research archive.
class_name ResearchScreen
extends Control

signal navigate_requested(screen_id: String, base_id: String)
signal help_requested
signal options_requested

const BRANCH_COLORS: Dictionary = {
	"core": Color(0.000, 0.831, 1.000),
	"engineering": Color(0.478, 0.898, 0.510),
	"military": Color(0.902, 0.224, 0.275),
	"harassment": Color(1.000, 0.820, 0.400),
	"diplomacy": Color(0.608, 0.365, 0.898),
}

const COLOR_CARD_BG := Color(0.102, 0.184, 0.294)
const COLOR_ACCENT_CYAN := Color(0.000, 0.831, 1.000)
const COLOR_ACCENT_GOLD := Color(1.000, 0.820, 0.400)
const COLOR_ACCENT_GREEN := Color(0.478, 0.898, 0.510)

var _state: RunState
var _base_ops: BaseOpsManager
var _roster: RosterManager
var _selected_base_id: String = "base_hq"
var _ui_initialized: bool = false

var _nav_bar: ManagementNavBar
var _status_label: Label
var _header_title: Label
var _sci_summary_label: Label
var _hire_sci_button: Button
var _new_res_button: Button
var _projects_vbox: VBoxContainer
var _right_vbox: VBoxContainer
var _new_res_modal: NewResearchModal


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

	var lh: HBoxContainer = root_vbox.get_node("BodyHBox/LeftPanel/LeftMargin/LeftVBox/LabHeaderHBox") as HBoxContainer
	_header_title = lh.get_node("HeaderTitle") as Label
	_sci_summary_label = lh.get_node("SciSummaryLabel") as Label
	_hire_sci_button = lh.get_node("HireSciButton") as Button
	_new_res_button = lh.get_node("NewResearchButton") as Button
	_projects_vbox = root_vbox.get_node("BodyHBox/LeftPanel/LeftMargin/LeftVBox/ProjectsScroll/ProjectsVBox") as VBoxContainer
	_right_vbox = root_vbox.get_node("BodyHBox/RightPanel/RightMargin/RightScroll/RightVBox") as VBoxContainer
	_new_res_modal = $NewResearchModal as NewResearchModal

	_nav_bar.navigate_requested.connect(func(sid: String) -> void: navigate_requested.emit(sid, _selected_base_id))
	_nav_bar.base_changed.connect(func(bid: String) -> void:
		_selected_base_id = bid
		refresh_all()
	)
	_nav_bar.help_requested.connect(func() -> void: help_requested.emit())
	_nav_bar.options_requested.connect(func() -> void: options_requested.emit())
	_hire_sci_button.pressed.connect(_on_hire_sci_pressed)
	_new_res_button.pressed.connect(open_new_research_modal)
	_new_res_modal.research_started.connect(func(_tid: String) -> void: refresh_all())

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
	_new_res_modal.close_modal()
	refresh_all()


func has_open_modal() -> bool:
	return _new_res_modal != null and _new_res_modal.visible


func open_new_research_modal() -> void:
	_ensure_ui_initialized()
	_play_sfx("ui_click")
	_new_res_modal.open_modal(_state, _base_ops)


func get_new_research_modal() -> NewResearchModal:
	_ensure_ui_initialized()
	return _new_res_modal


func get_header_title_text() -> String:
	_ensure_ui_initialized()
	return _header_title.text


func get_tutorial_spotlight(target_id: String) -> Control:
	_ensure_ui_initialized()
	match target_id:
		"tabs":
			return _nav_bar
		"research_panel":
			return $OuterMargin/RootVBox/BodyHBox/LeftPanel
		_:
			return null


func refresh_all() -> void:
	_ensure_ui_initialized()
	if _state == null or _base_ops == null:
		return
	_nav_bar.setup(_state, "research", _selected_base_id)
	_refresh_lab_header()
	_refresh_active_projects()
	_refresh_right_checklist()


func _on_locale_changed(_locale_code: String) -> void:
	if _state != null:
		refresh_all()


func _refresh_lab_header() -> void:
	_header_title.text = _t("res.title")
	var idle: int = _base_ops.get_idle_scientists(_state)
	var cap: int = _base_ops.get_scientist_capacity(_state)
	_sci_summary_label.text = _t("res.header.scientists", {"idle": idle, "total": _state.scientists, "cap": cap})
	_hire_sci_button.text = _t("res.button.hire_sci", {"cost": RunState.SCIENTIST_HIRE_COST})
	_hire_sci_button.disabled = (_state.scientists >= cap or _state.credits < RunState.SCIENTIST_HIRE_COST)
	_new_res_button.text = _t("res.button.new_research")


func _refresh_active_projects() -> void:
	_clear_children(_projects_vbox)
	if _state.active_research.is_empty():
		var card := _make_card(Color(0.28, 0.48, 0.72))
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 10)
		var lbl := Label.new()
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.text = _t("res.empty_projects")
		lbl.add_theme_font_size_override("font_size", 15)
		lbl.add_theme_color_override("font_color", Color(0.76, 0.86, 0.98))
		v.add_child(lbl)
		var cta := Button.new()
		cta.custom_minimum_size = Vector2(240, 44)
		cta.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		cta.text = _t("res.button.new_research")
		cta.pressed.connect(open_new_research_modal)
		v.add_child(cta)
		card.add_child(_wrap_margin(v, 20, 24))
		_projects_vbox.add_child(card)
		return

	var gd: Node = _get_game_data()
	var idle: int = _base_ops.get_idle_scientists(_state)
	var tm: Node = _get_tooltip_manager()

	for raw_tid: Variant in _state.active_research.keys():
		var tid: String = str(raw_tid)
		var tech: Dictionary = gd.call("get_technology", tid) as Dictionary if gd != null else {}
		var info: Dictionary = _base_ops.get_research_breakthrough_info(_state, tid)
		var sci: int = int(info.get("scientists", 0))
		var hrs: float = float(info.get("hours_spent", 0.0))
		var chance: float = float(info.get("chance", 0.0))
		var comp: int = int(tech.get("complexity", 50))
		var br: String = str(tech.get("branch", "core"))
		var bc: Color = BRANCH_COLORS.get(br, COLOR_ACCENT_CYAN)

		var card := _make_card(bc)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 6)

		var top_r := HBoxContainer.new()
		var nm := Label.new()
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nm.text = _data_str("technology", tid, "name", str(tech.get("name", tid)))
		nm.add_theme_font_size_override("font_size", 17)
		nm.add_theme_color_override("font_color", Color.WHITE)
		top_r.add_child(nm)

		var bl := Label.new()
		bl.text = _t("res.branch." + br)
		bl.add_theme_font_size_override("font_size", 12)
		bl.add_theme_color_override("font_color", bc.lightened(0.25))
		top_r.add_child(bl)
		v.add_child(top_r)

		var desc := Label.new()
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.text = _data_str("technology", tid, "description", str(tech.get("description", "")))
		desc.add_theme_font_size_override("font_size", 12)
		desc.add_theme_color_override("font_color", Color(0.84, 0.91, 1.0))
		v.add_child(desc)

		var gauge_bar := ProgressBar.new()
		gauge_bar.mouse_filter = Control.MOUSE_FILTER_PASS
		gauge_bar.min_value = 0.0
		gauge_bar.max_value = 100.0
		gauge_bar.value = clampf(chance * 100.0, 2.0, 100.0)
		gauge_bar.show_percentage = false
		gauge_bar.custom_minimum_size = Vector2(0, 14)
		var g_col: Color = COLOR_ACCENT_GREEN if chance >= 0.35 else (COLOR_ACCENT_GOLD if chance >= 0.15 else COLOR_ACCENT_CYAN)
		gauge_bar.add_theme_stylebox_override("background", _make_box(Color(0.05, 0.10, 0.18), Color(0.24, 0.36, 0.52), 1, 4))
		gauge_bar.add_theme_stylebox_override("fill", _make_box(g_col, g_col.lightened(0.2), 0, 4))
		v.add_child(gauge_bar)

		if tm != null and tm.has_method("bind_control"):
			tm.call("bind_control", gauge_bar, func() -> Dictionary:
				return {
					"title": _data_str("technology", tid, "name", tid),
					"summary": _t("res.tooltip.breakthrough_summary", {
						"tier": _translate_breakthrough(str(info.get("label", "Low"))),
						"pct": "%.1f" % (chance * 100.0),
					}),
					"details": _t("res.tooltip.breakthrough_details", {
						"sci": sci,
						"hours": "%.0f" % hrs,
						"comp": comp,
						"pct": "%.2f" % (chance * 100.0),
					}),
					"accent_color": g_col,
				}
			)

		var bot_r := HBoxContainer.new()
		bot_r.add_theme_constant_override("separation", 8)
		var stat_l := Label.new()
		stat_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		stat_l.text = _t("res.project.status", {
			"tier": _translate_breakthrough(str(info.get("label", "Low"))),
			"hours": "%.0f" % hrs,
			"sci": sci,
		})
		stat_l.add_theme_font_size_override("font_size", 12)
		stat_l.add_theme_color_override("font_color", g_col)
		bot_r.add_child(stat_l)

		var m_btn := Button.new()
		m_btn.custom_minimum_size = Vector2(32, 28)
		m_btn.text = "-"
		m_btn.disabled = (sci <= 0)
		m_btn.pressed.connect(func() -> void:
			_base_ops.start_or_update_research(_state, tid, sci - 1)
			_play_sfx("ui_click")
			refresh_all()
		)
		bot_r.add_child(m_btn)

		var p_btn := Button.new()
		p_btn.custom_minimum_size = Vector2(32, 28)
		p_btn.text = "+"
		p_btn.disabled = (idle <= 0)
		p_btn.pressed.connect(func() -> void:
			_base_ops.start_or_update_research(_state, tid, sci + 1)
			_play_sfx("ui_click")
			refresh_all()
		)
		bot_r.add_child(p_btn)
		v.add_child(bot_r)

		card.add_child(_wrap_margin(v, 14, 10))
		_projects_vbox.add_child(card)


func _refresh_right_checklist() -> void:
	_clear_children(_right_vbox)
	var gd: Node = _get_game_data()
	var tm: Node = _get_tooltip_manager()

	# Alien Tech Checklist
	var at_hdr := Label.new()
	at_hdr.text = _t("res.header.alien_tech", {"count": _state.obtained_alien_tech_ids.size(), "total": (gd.get("alien_tech_by_id") as Dictionary).size() if gd != null else 9})
	at_hdr.add_theme_font_size_override("font_size", 14)
	at_hdr.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
	_right_vbox.add_child(at_hdr)

	var at_map: Dictionary = gd.get("alien_tech_by_id") as Dictionary if gd != null else {}
	var at_ids: Array = at_map.keys()
	at_ids.sort()
	for raw_aid: Variant in at_ids:
		var aid: String = str(raw_aid)
		var item: Dictionary = at_map[raw_aid] as Dictionary
		var got: bool = _state.obtained_alien_tech_ids.has(aid)
		var dup_val: int = int(item.get("duplicate_credit_value", 0))
		var card := _make_card(COLOR_ACCENT_GREEN if got else Color(0.24, 0.34, 0.48))
		card.mouse_filter = Control.MOUSE_FILTER_PASS
		var lbl := Label.new()
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.add_theme_font_size_override("font_size", 12)
		if got:
			lbl.text = _t("res.alien_tech.collected", {
				"name": _data_str("alien_tech", aid, "name", str(item.get("name", aid))),
				"credits": dup_val,
			})
			lbl.add_theme_color_override("font_color", COLOR_ACCENT_GREEN)
		else:
			lbl.text = _t("res.alien_tech.missing")
			lbl.add_theme_color_override("font_color", Color(0.56, 0.66, 0.80))
		card.add_child(_wrap_margin(lbl, 8, 6))
		if got and tm != null and tm.has_method("bind_control"):
			tm.call("bind_control", card, func() -> Dictionary:
				return {
					"title": _data_str("alien_tech", aid, "name", str(item.get("name", aid))),
					"summary": _t("res.alien_tech.dup_note", {"credits": dup_val}),
					"details": _data_str("alien_tech", aid, "description", str(item.get("description", ""))),
					"accent_color": COLOR_ACCENT_GREEN,
				}
			)
		_right_vbox.add_child(card)

	var sep := HSeparator.new()
	_right_vbox.add_child(sep)

	# Completed Technologies
	var done_hdr := Label.new()
	done_hdr.text = _t("res.header.completed", {"count": _state.researched_tech_ids.size()})
	done_hdr.add_theme_font_size_override("font_size", 14)
	done_hdr.add_theme_color_override("font_color", COLOR_ACCENT_CYAN)
	_right_vbox.add_child(done_hdr)

	if _state.researched_tech_ids.is_empty():
		var el := Label.new()
		el.text = _t("res.completed_none")
		el.add_theme_font_size_override("font_size", 12)
		el.add_theme_color_override("font_color", Color(0.62, 0.74, 0.88))
		_right_vbox.add_child(el)
	else:
		for tid: String in _state.researched_tech_ids:
			var tech: Dictionary = gd.call("get_technology", tid) as Dictionary if gd != null else {}
			var card := _make_card(COLOR_ACCENT_CYAN)
			card.mouse_filter = Control.MOUSE_FILTER_PASS
			var lbl := Label.new()
			lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			lbl.text = _data_str("technology", tid, "name", str(tech.get("name", tid)))
			lbl.add_theme_font_size_override("font_size", 12)
			card.add_child(_wrap_margin(lbl, 8, 6))
			if tm != null and tm.has_method("bind_control"):
				tm.call("bind_control", card, func() -> Dictionary:
					return {
						"title": _data_str("technology", tid, "name", str(tech.get("name", tid))),
						"summary": _t("res.branch." + str(tech.get("branch", "core"))),
						"details": _data_str("technology", tid, "description", str(tech.get("description", ""))),
						"accent_color": COLOR_ACCENT_CYAN,
					}
				)
			_right_vbox.add_child(card)


func _on_hire_sci_pressed() -> void:
	var res: Dictionary = _base_ops.hire_scientist(_state)
	_play_sfx("ui_confirm" if bool(res.get("ok", false)) else "ui_cancel")
	if not bool(res.get("ok", false)):
		_status_label.text = _t(str(res.get("reason_key", "geoscape.error.not_enough_credits")))
		_status_label.visible = true
	else:
		_status_label.visible = false
	refresh_all()


func _translate_breakthrough(label_en: String) -> String:
	match label_en:
		"Imminent Breakthrough":
			return _t("base.breakthrough.imminent")
		"High":
			return _t("base.breakthrough.high")
		"Good":
			return _t("base.breakthrough.good")
		_:
			return _t("base.breakthrough.low")


func _make_card(border_col: Color) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _make_box(COLOR_CARD_BG, Color(border_col.r, border_col.g, border_col.b, 0.55), 2, 8))
	return p


func _wrap_margin(child: Control, px: int = 10, py: int = 8) -> MarginContainer:
	var m := MarginContainer.new()
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_theme_constant_override("margin_left", px)
	m.add_theme_constant_override("margin_right", px)
	m.add_theme_constant_override("margin_top", py)
	m.add_theme_constant_override("margin_bottom", py)
	m.add_child(child)
	return m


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


func _data_str(domain: String, record_id: String, field: String, fallback: String) -> String:
	var loc: Node = _get_loc()
	if loc != null and loc.has_method("data_str"):
		return str(loc.call("data_str", domain, record_id, field, fallback))
	return fallback
