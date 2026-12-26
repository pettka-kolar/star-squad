# res://scripts/geoscape/ufo_dispatch_modal.gd
# Dedicated UFO Interception Dispatch Modal allowing multi-interceptor scrambling
# sorted by fastest ETA with Shift-expandable pilot/pod tooltips.
class_name UfoDispatchModal
extends Control

signal launch_confirmed(ufo_id: String, fighter_ids: Array[String])
signal cancelled

const COLOR_CARD_BG := Color(0.102, 0.184, 0.294)
const COLOR_CARD_SELECTED := Color(0.135, 0.275, 0.425)
const COLOR_ACCENT_CYAN := Color(0.000, 0.831, 1.000)
const COLOR_ACCENT_GOLD := Color(1.000, 0.820, 0.400)
const COLOR_ACCENT_GREEN := Color(0.478, 0.898, 0.510)
const COLOR_ACCENT_RED := Color(0.902, 0.224, 0.275)

var _sim: GeoscapeSim
var _ufo_id: String = ""
var _selected_fighter_ids: Array[String] = []
var _options: Array[Dictionary] = []
var _ui_initialized: bool = false

var _ufo_icon: TextureRect
var _header_title: Label
var _ufo_meta_label: Label
var _list_header: Label
var _interceptors_vbox: VBoxContainer
var _selected_count_label: Label
var _cancel_button: Button
var _launch_button: Button


func _ready() -> void:
	_ensure_ui_initialized()


func _ensure_ui_initialized() -> void:
	if _ui_initialized:
		return
	var mv: VBoxContainer = $CenterContainer/ModalPanel/ModalMargin/ModalVBox
	_ufo_icon = mv.get_node("HeaderCard/HeaderMargin/HeaderHBox/UfoIcon") as TextureRect
	_header_title = mv.get_node("HeaderCard/HeaderMargin/HeaderHBox/HeaderInfoVBox/HeaderTitle") as Label
	_ufo_meta_label = mv.get_node("HeaderCard/HeaderMargin/HeaderHBox/HeaderInfoVBox/UfoMetaLabel") as Label
	_list_header = mv.get_node("ListHeader") as Label
	_interceptors_vbox = mv.get_node("Scroll/InterceptorsVBox") as VBoxContainer
	_selected_count_label = mv.get_node("FooterHBox/SelectedCountLabel") as Label
	_cancel_button = mv.get_node("FooterHBox/CancelButton") as Button
	_launch_button = mv.get_node("FooterHBox/LaunchButton") as Button

	_cancel_button.pressed.connect(_on_cancel_pressed)
	_launch_button.pressed.connect(_on_launch_pressed)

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


func open_dispatch(sim: GeoscapeSim, ufo_id: String) -> void:
	_ensure_ui_initialized()
	_sim = sim
	_ufo_id = ufo_id
	_selected_fighter_ids.clear()
	_options = _sim.get_interceptor_dispatch_options(_ufo_id) if _sim != null else []

	# Auto-preselect the fastest ready interceptor
	for opt: Dictionary in _options:
		if bool(opt.get("can_dispatch", false)):
			_selected_fighter_ids.append(str(opt["fighter_id"]))
			break

	visible = true
	_render()


func close_dispatch() -> void:
	visible = false
	_clear_children(_interceptors_vbox)


func get_header_title_text() -> String:
	_ensure_ui_initialized()
	return _header_title.text


func get_selected_count_text() -> String:
	_ensure_ui_initialized()
	return _selected_count_label.text


func get_launch_button() -> Button:
	_ensure_ui_initialized()
	return _launch_button


func get_cancel_button() -> Button:
	_ensure_ui_initialized()
	return _cancel_button


func _on_locale_changed(_locale_code: String) -> void:
	if visible:
		_render()


func _render() -> void:
	if _sim == null or _sim.state == null:
		return
	var ufo: Dictionary = _sim.state.get_ufo(_ufo_id)
	var ufo_type_id: String = str(ufo.get("ufo_type", "scout_saucer"))
	var goal_id: String = str(ufo.get("goal", "scout"))
	var cont_id: String = str(ufo.get("continent_id", "europe"))
	var tier: int = int(ufo.get("tier", 1))
	var pos: Vector2 = ufo.get("pos", Vector2.ZERO) as Vector2
	var speed: float = float(ufo.get("speed", 0.028))

	_header_title.text = _t("dispatch.title", {
		"type": _t("geoscape.ufo_type." + ufo_type_id, {}, "ufo_type"),
	})
	_ufo_meta_label.text = _t("dispatch.ufo_meta", {
		"goal": _t("geoscape.goal." + goal_id, {}, "ufo_goal"),
		"tier": tier,
		"continent": _t("geoscape.continent." + cont_id, {}, "continent"),
		"x": roundi(pos.x * 100.0),
		"y": roundi(pos.y * 100.0),
		"speed": "%.2f" % speed,
	})
	_list_header.text = _t("dispatch.header.interceptors")
	_cancel_button.text = _t("dispatch.button.cancel")
	_launch_button.text = _t("dispatch.button.launch")

	var ufo_class_id: String = str(ufo.get("ufo_class_id", "ufo_scout"))
	var ufo_tex: Texture2D = AssetLibrary.get_ufo_icon(ufo_class_id)
	if ufo_tex == null:
		var ufo_path: String = "res://assets/comics/ufos/%s.png" % ufo_type_id
		ufo_tex = AssetLibrary.get_comic_panel_texture(ufo_path)
	if ufo_tex == null:
		ufo_tex = AssetLibrary.get_challenge_portrait("zippy_ambush_drone", "alien_guard")
	_ufo_icon.texture = ufo_tex
	_ufo_icon.visible = (ufo_tex != null)

	_options = _sim.get_interceptor_dispatch_options(_ufo_id)
	_clear_children(_interceptors_vbox)

	for opt: Dictionary in _options:
		_interceptors_vbox.add_child(_build_interceptor_card(opt))

	_refresh_footer()


func _build_interceptor_card(opt: Dictionary) -> Control:
	var f_id: String = str(opt.get("fighter_id", ""))
	var can_dispatch: bool = bool(opt.get("can_dispatch", false))
	var is_selected: bool = _selected_fighter_ids.has(f_id)
	var status: String = str(opt.get("status", "ready"))
	var hp: int = int(opt.get("hp", 0))
	var max_hp: int = maxi(1, int(opt.get("max_hp", 10)))
	var eta_hrs: float = float(opt.get("eta_hours", 0.0))
	var pilot: Dictionary = opt.get("pilot", {}) as Dictionary
	var pilot_name: String = str(pilot.get("name", ""))
	var pilot_gender: String = str(pilot.get("gender", "m"))
	var f_nk: String = str(opt.get("fighter_name_key", ""))
	var f_name: String = _t(f_nk) if not f_nk.is_empty() else str(opt.get("fighter_name", f_id))
	var b_nk: String = str(opt.get("base_name_key", ""))
	var b_name: String = _t(b_nk, {"num": int(opt.get("base_name_num", 2))}) if not b_nk.is_empty() else str(opt.get("base_name", ""))

	var card := PanelContainer.new()
	var bg: Color = COLOR_CARD_SELECTED if is_selected else COLOR_CARD_BG
	var border: Color = COLOR_ACCENT_CYAN if is_selected else (Color(0.28, 0.44, 0.62) if can_dispatch else Color(0.32, 0.24, 0.26))
	card.add_theme_stylebox_override("panel", _make_box(bg, border, 2 if is_selected else 1, 8))

	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 10)
	m.add_theme_constant_override("margin_right", 12)
	m.add_theme_constant_override("margin_top", 8)
	m.add_theme_constant_override("margin_bottom", 8)
	card.add_child(m)

	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	m.add_child(h)

	var cb := CheckBox.new()
	cb.disabled = not can_dispatch
	cb.button_pressed = is_selected and can_dispatch
	cb.toggled.connect(func(pressed: bool) -> void:
		if pressed:
			if not _selected_fighter_ids.has(f_id):
				_selected_fighter_ids.append(f_id)
		else:
			_selected_fighter_ids.erase(f_id)
		_play_sfx("ui_click")
		_render()
	)
	h.add_child(cb)

	var hull_id: String = str(opt.get("hull_id", "sky_dart_mk1"))
	var hull_tex: Texture2D = AssetLibrary.get_interceptor_icon(hull_id)
	if hull_tex != null:
		var ht := TextureRect.new()
		ht.custom_minimum_size = Vector2(44, 44)
		ht.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ht.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ht.texture = hull_tex
		if not can_dispatch:
			ht.modulate = Color(0.45, 0.45, 0.52, 0.65)
		h.add_child(ht)

	var portrait_tex: Texture2D = AssetLibrary.get_pilot_portrait(str(pilot.get("id", "")))
	if portrait_tex != null:
		var pt := TextureRect.new()
		pt.custom_minimum_size = Vector2(48, 48)
		pt.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pt.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pt.texture = portrait_tex
		if not can_dispatch:
			pt.modulate = Color(0.45, 0.45, 0.52, 0.65)
		h.add_child(pt)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 3)
	h.add_child(info)

	var top_line := HBoxContainer.new()
	top_line.add_theme_constant_override("separation", 8)
	info.add_child(top_line)

	var title_lbl := Label.new()
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.text = _t("dispatch.fighter_header", {
		"fighter": f_name,
		"base": b_name,
	})
	title_lbl.add_theme_font_size_override("font_size", 14)
	title_lbl.add_theme_color_override("font_color", Color.WHITE if can_dispatch else Color(0.68, 0.72, 0.80))
	top_line.add_child(title_lbl)

	var status_lbl := Label.new()
	status_lbl.text = _format_status_badge(status, pilot_gender)
	status_lbl.add_theme_font_size_override("font_size", 12)
	status_lbl.add_theme_color_override("font_color", COLOR_ACCENT_GREEN if can_dispatch else COLOR_ACCENT_RED)
	top_line.add_child(status_lbl)

	var sub_line := HBoxContainer.new()
	sub_line.add_theme_constant_override("separation", 10)
	info.add_child(sub_line)

	var pilot_lbl := Label.new()
	pilot_lbl.text = _t("dispatch.pilot_line", {
		"pilot": pilot_name if not pilot_name.is_empty() else _t("dispatch.no_pilot_short"),
	})
	pilot_lbl.add_theme_font_size_override("font_size", 12)
	pilot_lbl.add_theme_color_override("font_color", Color(0.80, 0.89, 1.0))
	sub_line.add_child(pilot_lbl)

	var hp_bar := ProgressBar.new()
	hp_bar.min_value = 0.0
	hp_bar.max_value = float(max_hp)
	hp_bar.value = float(hp)
	hp_bar.show_percentage = false
	hp_bar.custom_minimum_size = Vector2(90, 12)
	hp_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var hp_col: Color = COLOR_ACCENT_GREEN if hp >= max_hp * 0.6 else (COLOR_ACCENT_GOLD if hp >= max_hp * 0.3 else COLOR_ACCENT_RED)
	hp_bar.add_theme_stylebox_override("fill", _make_box(hp_col, hp_col.lightened(0.2), 0, 3))
	hp_bar.add_theme_stylebox_override("background", _make_box(Color(0.05, 0.10, 0.18), Color(0.22, 0.34, 0.50), 1, 3))
	sub_line.add_child(hp_bar)

	var hp_lbl := Label.new()
	hp_lbl.text = _t("intercept.fighter_hp", {"hp": hp, "max_hp": max_hp})
	hp_lbl.add_theme_font_size_override("font_size", 11)
	sub_line.add_child(hp_lbl)

	var upgrades: Array = opt.get("upgrades", []) as Array
	for raw_uid: Variant in upgrades:
		var uid: String = str(raw_uid)
		var utex: Texture2D = AssetLibrary.get_manufacturable_icon(uid, {"category": "fighter_upgrade"})
		if utex != null:
			var uicon := TextureRect.new()
			uicon.custom_minimum_size = Vector2(18, 18)
			uicon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			uicon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			uicon.texture = utex
			sub_line.add_child(uicon)

	var eta_lbl := Label.new()
	eta_lbl.custom_minimum_size = Vector2(96, 0)
	eta_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	eta_lbl.text = _t("dispatch.eta_hours", {"hours": "%.1f" % eta_hrs})
	eta_lbl.add_theme_font_size_override("font_size", 13)
	eta_lbl.add_theme_color_override("font_color", COLOR_ACCENT_GOLD if can_dispatch else Color(0.58, 0.62, 0.70))
	h.add_child(eta_lbl)

	var tm: Node = _get_tooltip_manager()
	if tm != null and tm.has_method("bind_control"):
		tm.call("bind_control", card, func() -> Dictionary:
			return _build_dispatch_tooltip(opt, f_name, pilot_name, pilot_gender, status)
		)

	return card


func _build_dispatch_tooltip(opt: Dictionary, f_name: String, pilot_name: String, pilot_gender: String, status: String) -> Dictionary:
	var pilot: Dictionary = opt.get("pilot", {}) as Dictionary
	var attrs: Dictionary = pilot.get("attributes", {}) as Dictionary
	var dist: float = float(opt.get("distance", 0.0))
	var speed: float = float(opt.get("speed", 0.065))
	var eta: float = float(opt.get("eta_hours", 0.0))
	var upgrades: Array = opt.get("upgrades", []) as Array
	var upg_names: Array[String] = []
	for raw_uid: Variant in upgrades:
		upg_names.append(_data_str("manufacturable", str(raw_uid), "name", str(raw_uid)))
	var upg_line: String = ", ".join(upg_names) if not upg_names.is_empty() else _t("dispatch.tooltip.no_upgrades")

	var summary: String = _t("dispatch.tooltip.summary", {
		"status": _format_status_badge(status, pilot_gender),
		"eta": "%.1f" % eta,
	})
	var details: String = _t("dispatch.tooltip.details", {
		"pilot": pilot_name if not pilot_name.is_empty() else _t("dispatch.no_pilot_short"),
		"gunnery": int(attrs.get("gunnery", 0)),
		"evasion": int(attrs.get("evasion", 0)),
		"systems": int(attrs.get("systems", 0)),
		"upgrades": upg_line,
		"dist": "%.2f" % dist,
		"speed": "%.3f" % speed,
		"eta": "%.1f" % eta,
	})
	return {
		"title": f_name,
		"summary": summary,
		"details": details,
		"accent_color": COLOR_ACCENT_CYAN if bool(opt.get("can_dispatch", false)) else COLOR_ACCENT_RED,
	}


func _format_status_badge(status: String, pilot_gender: String) -> String:
	match status:
		"ready":
			return _t("dispatch.status.ready")
		"in_flight":
			return _t("dispatch.status.in_flight")
		"repairing":
			return _t("dispatch.status.repairing")
		"no_pilot":
			return _t("dispatch.status.no_pilot")
		"pilot_ko":
			return _tg("dispatch.status.pilot_ko", pilot_gender, {}, "pilot_status")
		_:
			return _t("dispatch.status.in_flight")


func _refresh_footer() -> void:
	var count: int = _selected_fighter_ids.size()
	_selected_count_label.text = _tn("dispatch.selected_one", "dispatch.selected_many", count, {"count": count})
	_launch_button.disabled = (count == 0)


func _on_cancel_pressed() -> void:
	_play_sfx("ui_cancel")
	close_dispatch()
	cancelled.emit()


func _on_launch_pressed() -> void:
	if _selected_fighter_ids.is_empty():
		return
	_play_sfx("ui_confirm")
	var ids_copy: Array[String] = _selected_fighter_ids.duplicate()
	var uid: String = _ufo_id
	close_dispatch()
	launch_confirmed.emit(uid, ids_copy)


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


func _tn(singular: String, plural: String, count: int, params: Dictionary = {}, ctx: String = "") -> String:
	var loc: Node = _get_loc()
	if loc != null and loc.has_method("tn"):
		return str(loc.call("tn", singular, plural, count, params, ctx))
	return singular if count == 1 else plural


func _tg(key: String, gender: String, params: Dictionary = {}, ctx: String = "") -> String:
	var loc: Node = _get_loc()
	if loc != null and loc.has_method("tg"):
		return str(loc.call("tg", key, gender, params, ctx))
	return key


func _data_str(domain: String, record_id: String, field: String, fallback: String) -> String:
	var loc: Node = _get_loc()
	if loc != null and loc.has_method("data_str"):
		return str(loc.call("data_str", domain, record_id, field, fallback))
	return fallback
