# res://scripts/base/new_research_modal.gd
# Modal overlay for launching a new parallel Research project while respecting
# zero-spoiler is_hidden_until_prereqs gating (GDD v1.1 Section 7).
class_name NewResearchModal
extends Control

signal research_started(tech_id: String)
signal cancelled

const BRANCHES: Array[String] = ["all", "core", "engineering", "military", "harassment", "diplomacy"]

const BRANCH_COLORS: Dictionary = {
	"core": Color(0.000, 0.831, 1.000),
	"engineering": Color(0.478, 0.898, 0.510),
	"military": Color(0.902, 0.224, 0.275),
	"harassment": Color(1.000, 0.820, 0.400),
	"diplomacy": Color(0.608, 0.365, 0.898),
}

const COLOR_CARD_BG := Color(0.102, 0.184, 0.294)
const COLOR_CARD_SELECTED := Color(0.135, 0.275, 0.425)
const COLOR_ACCENT_CYAN := Color(0.000, 0.831, 1.000)
const COLOR_ACCENT_GOLD := Color(1.000, 0.820, 0.400)

var _state: RunState
var _base_ops: BaseOpsManager
var _selected_branch: String = "all"
var _show_locked: bool = false
var _selected_tech_id: String = ""
var _scientists: int = 1
var _ui_initialized: bool = false

var _header_title: Label
var _branches_hbox: HBoxContainer
var _tech_vbox: VBoxContainer
var _config_vbox: VBoxContainer
var _error_label: Label
var _cancel_button: Button
var _start_button: Button


func _ready() -> void:
	_ensure_ui_initialized()


func _ensure_ui_initialized() -> void:
	if _ui_initialized:
		return
	var mv: VBoxContainer = $CenterContainer/ModalPanel/ModalMargin/ModalVBox
	_header_title = mv.get_node("HeaderTitle") as Label
	_branches_hbox = mv.get_node("BranchesHBox") as HBoxContainer
	_tech_vbox = mv.get_node("BodyHBox/TechScroll/TechVBox") as VBoxContainer
	_config_vbox = mv.get_node("BodyHBox/ConfigPanel/ConfigMargin/ConfigVBox") as VBoxContainer
	_error_label = mv.get_node("FooterHBox/ErrorLabel") as Label
	_cancel_button = mv.get_node("FooterHBox/CancelButton") as Button
	_start_button = mv.get_node("FooterHBox/StartButton") as Button

	_cancel_button.pressed.connect(_on_cancel_pressed)
	_start_button.pressed.connect(_on_start_pressed)

	var loc: Node = _get_loc()
	if loc != null and loc.has_signal("locale_changed") and not loc.is_connected("locale_changed", _on_locale_changed):
		loc.connect("locale_changed", _on_locale_changed)

	_ui_initialized = true


func _exit_tree() -> void:
	var loc: Node = _get_loc()
	if loc != null and loc.has_signal("locale_changed") and loc.is_connected("locale_changed", _on_locale_changed):
		loc.disconnect("locale_changed", _on_locale_changed)


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey:
		var ek: InputEventKey = event as InputEventKey
		if ek.pressed and not ek.echo and ek.keycode == KEY_ESCAPE:
			_on_cancel_pressed()
			get_viewport().set_input_as_handled()


func open_modal(run_state: RunState, base_ops: BaseOpsManager) -> void:
	_ensure_ui_initialized()
	_state = run_state
	_base_ops = base_ops
	_selected_branch = "all"
	_show_locked = false
	var idle: int = _base_ops.get_idle_scientists(_state) if _base_ops != null else 1
	_scientists = maxi(1, mini(2, idle))
	_error_label.text = ""
	visible = true
	_ensure_valid_selection()
	_render()


func close_modal() -> void:
	visible = false


func select_branch(branch: String) -> void:
	if BRANCHES.has(branch):
		_selected_branch = branch
		_ensure_valid_selection()
		_render()


func select_tech(tech_id: String) -> void:
	_selected_tech_id = tech_id
	_error_label.text = ""
	_render()


func get_available_tech_ids() -> Array[String]:
	var out: Array[String] = []
	if _state == null or _base_ops == null:
		return out
	for tech: Dictionary in _base_ops.get_visible_technologies(_state):
		out.append(str(tech.get("id", "")))
	return out


func get_start_button() -> Button:
	_ensure_ui_initialized()
	return _start_button


func get_cancel_button() -> Button:
	_ensure_ui_initialized()
	return _cancel_button


func _on_locale_changed(_locale_code: String) -> void:
	if visible:
		_render()


func _ensure_valid_selection() -> void:
	if _state == null or _base_ops == null:
		return
	var avail: Array[Dictionary] = _base_ops.get_visible_technologies(_state)
	var first_id: String = ""
	var still_valid: bool = false
	for t: Dictionary in avail:
		var tid: String = str(t.get("id", ""))
		if _state.active_research.has(tid):
			continue
		if _selected_branch != "all" and str(t.get("branch", "")) != _selected_branch:
			continue
		if first_id.is_empty():
			first_id = tid
		if tid == _selected_tech_id:
			still_valid = true
	if not still_valid:
		_selected_tech_id = first_id


func _render() -> void:
	if _state == null or _base_ops == null:
		return
	_header_title.text = _t("res.modal.title")
	_cancel_button.text = _t("dispatch.button.cancel")
	_start_button.text = _t("res.modal.start")

	# Branch filter chips + Show Locked toggle
	_clear_children(_branches_hbox)
	for br: String in BRANCHES:
		var bb := Button.new()
		bb.custom_minimum_size = Vector2(0, 30)
		bb.text = _t("res.branch." + br)
		var active: bool = (_selected_branch == br)
		var bc: Color = BRANCH_COLORS.get(br, COLOR_ACCENT_CYAN)
		UiButtonStyler.style_chip(bb, active, bc, 12.0, 5.0)
		bb.pressed.connect(func() -> void:
			_play_sfx("ui_click")
			select_branch(br)
		)
		_branches_hbox.add_child(bb)

	var locked_cb := CheckBox.new()
	locked_cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	locked_cb.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	locked_cb.text = _t("res.modal.show_locked")
	locked_cb.button_pressed = _show_locked
	locked_cb.toggled.connect(func(pressed: bool) -> void:
		_show_locked = pressed
		_render()
	)
	_branches_hbox.add_child(locked_cb)

	# Tech list
	_clear_children(_tech_vbox)
	var avail_list: Array[Dictionary] = _base_ops.get_visible_technologies(_state)
	var avail_ids: Dictionary = {}
	var selected_tech: Dictionary = {}
	var selected_is_locked: bool = false

	for tech: Dictionary in avail_list:
		var tid: String = str(tech.get("id", ""))
		avail_ids[tid] = true
		if _state.active_research.has(tid):
			continue
		if _selected_branch != "all" and str(tech.get("branch", "")) != _selected_branch:
			continue
		var is_sel: bool = (tid == _selected_tech_id)
		if is_sel:
			selected_tech = tech
		_tech_vbox.add_child(_build_tech_card(tech, is_sel, false))

	if _show_locked:
		var gd: Node = _get_game_data()
		var all_techs: Array = (gd.get("technologies_by_id") as Dictionary).values() if gd != null else []
		for raw_t: Variant in all_techs:
			var tech: Dictionary = raw_t as Dictionary
			var tid: String = str(tech.get("id", ""))
			if avail_ids.has(tid) or _state.researched_tech_ids.has(tid) or _state.active_research.has(tid):
				continue
			# Strict zero-spoiler rule: never reveal hidden techs!
			if bool(tech.get("is_hidden_until_prereqs", false)):
				continue
			if _selected_branch != "all" and str(tech.get("branch", "")) != _selected_branch:
				continue
			var is_sel: bool = (tid == _selected_tech_id)
			if is_sel:
				selected_tech = tech
				selected_is_locked = true
			_tech_vbox.add_child(_build_tech_card(tech, is_sel, true))

	_render_configurator(selected_tech, selected_is_locked)


func _build_tech_card(tech: Dictionary, is_sel: bool, is_locked: bool) -> Control:
	var tid: String = str(tech.get("id", ""))
	var br: String = str(tech.get("branch", "core"))
	var bc: Color = BRANCH_COLORS.get(br, COLOR_ACCENT_CYAN)
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(0, 74)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var bg: Color = COLOR_CARD_SELECTED if is_sel else COLOR_CARD_BG
	var bd: Color = COLOR_ACCENT_GOLD if is_sel else (Color(0.32, 0.28, 0.36) if is_locked else bc)
	UiButtonStyler.style_card_button(btn, bg, bd, is_sel, 8)
	btn.pressed.connect(func() -> void:
		_play_sfx("ui_click")
		select_tech(tid)
	)

	var m := MarginContainer.new()
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_theme_constant_override("margin_left", 12)
	m.add_theme_constant_override("margin_right", 12)
	m.add_theme_constant_override("margin_top", 8)
	m.add_theme_constant_override("margin_bottom", 8)
	btn.add_child(m)

	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", 3)
	m.add_child(v)

	var top_r := HBoxContainer.new()
	top_r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var nm := Label.new()
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nm.text = _data_str("technology", tid, "name", str(tech.get("name", tid)))
	nm.add_theme_font_size_override("font_size", 14)
	nm.add_theme_color_override("font_color", Color(0.68, 0.72, 0.80) if is_locked else Color.WHITE)
	top_r.add_child(nm)

	var bl := Label.new()
	bl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bl.text = _t("res.branch." + br) + (" · " + _t("res.badge.locked") if is_locked else "")
	bl.add_theme_font_size_override("font_size", 11)
	bl.add_theme_color_override("font_color", bc.lightened(0.25))
	top_r.add_child(bl)
	v.add_child(top_r)

	var comp_l := Label.new()
	comp_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	comp_l.text = _t("res.card.complexity", {"val": int(tech.get("complexity", 50))})
	comp_l.add_theme_font_size_override("font_size", 11)
	comp_l.add_theme_color_override("font_color", Color(0.78, 0.88, 0.98))
	v.add_child(comp_l)
	return btn


func _render_configurator(tech: Dictionary, is_locked: bool) -> void:
	_clear_children(_config_vbox)
	if tech.is_empty():
		_start_button.disabled = true
		var nl := Label.new()
		nl.text = _t("res.modal.select_prompt")
		nl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_config_vbox.add_child(nl)
		return

	var tid: String = str(tech.get("id", ""))
	var br: String = str(tech.get("branch", "core"))
	var bc: Color = BRANCH_COLORS.get(br, COLOR_ACCENT_CYAN)
	var idle_sci: int = _base_ops.get_idle_scientists(_state)

	var title := Label.new()
	title.text = _data_str("technology", tid, "name", str(tech.get("name", tid)))
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", bc.lightened(0.2))
	_config_vbox.add_child(title)

	var desc := Label.new()
	desc.text = _data_str("technology", tid, "description", str(tech.get("description", "")))
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.add_theme_font_size_override("font_size", 12)
	desc.add_theme_color_override("font_color", Color(0.84, 0.91, 1.0))
	_config_vbox.add_child(desc)

	var unlocks: Dictionary = tech.get("unlocks", {}) as Dictionary
	var unlock_names: Array[String] = []
	for raw_m: Variant in unlocks.get("manufacturables", []):
		unlock_names.append(_data_str("manufacturable", str(raw_m), "name", str(raw_m)))
	for raw_e: Variant in unlocks.get("global_effects", []):
		unlock_names.append(str(raw_e).replace("_", " ").capitalize())
	if not unlock_names.is_empty():
		var ul := Label.new()
		ul.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ul.text = _t("res.config.unlocks", {"items": ", ".join(unlock_names)})
		ul.add_theme_font_size_override("font_size", 12)
		ul.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
		_config_vbox.add_child(ul)

	if not is_locked:
		var s_row := HBoxContainer.new()
		s_row.add_theme_constant_override("separation", 8)
		var s_lbl := Label.new()
		s_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		s_lbl.text = _t("res.config.scientists", {"count": _scientists, "idle": idle_sci})
		s_row.add_child(s_lbl)
		var sm_btn := Button.new()
		sm_btn.custom_minimum_size = Vector2(36, 30)
		sm_btn.text = "-"
		sm_btn.disabled = (_scientists <= 1)
		sm_btn.pressed.connect(func() -> void:
			_scientists = maxi(1, _scientists - 1)
			_play_sfx("ui_click")
			_render()
		)
		s_row.add_child(sm_btn)
		var sp_btn := Button.new()
		sp_btn.custom_minimum_size = Vector2(36, 30)
		sp_btn.text = "+"
		sp_btn.disabled = (_scientists >= maxi(1, idle_sci))
		sp_btn.pressed.connect(func() -> void:
			_scientists = mini(maxi(1, idle_sci), _scientists + 1)
			_play_sfx("ui_click")
			_render()
		)
		s_row.add_child(sp_btn)
		_config_vbox.add_child(s_row)

		var gd: Node = _get_game_data()
		var chance: float = float(gd.call("calculate_hourly_breakthrough_chance", tid, _scientists, 0.0)) if gd != null else 0.0
		var tier_en: String = str(gd.call("get_breakthrough_label", chance)) if gd != null else "Low"
		var preview_l := Label.new()
		preview_l.text = _t("res.config.preview_tier", {"tier": _translate_breakthrough(tier_en), "pct": "%.1f" % (chance * 100.0)})
		preview_l.add_theme_color_override("font_color", COLOR_ACCENT_CYAN)
		_config_vbox.add_child(preview_l)

	_start_button.disabled = (is_locked or idle_sci < _scientists)


func _on_start_pressed() -> void:
	if _selected_tech_id.is_empty() or _state == null or _base_ops == null:
		return
	var res: Dictionary = _base_ops.start_or_update_research(_state, _selected_tech_id, _scientists)
	if bool(res.get("ok", false)):
		_play_sfx("ui_confirm")
		visible = false
		research_started.emit(_selected_tech_id)
	else:
		_play_sfx("ui_cancel")
		_error_label.text = _t(str(res.get("reason_key", "base.error.tech_locked")))


func _on_cancel_pressed() -> void:
	_play_sfx("ui_cancel")
	visible = false
	cancelled.emit()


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
