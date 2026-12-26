# res://scripts/base/new_production_modal.gd
# Modal overlay for picking a Workshop blueprint, Quantity, and Technicians with live ETA.
class_name NewProductionModal
extends Control

signal production_started(order_id: String)
signal cancelled

const CATEGORIES: Array[String] = ["material", "consumable", "weapon", "armor", "fighter_upgrade", "craft"]

const COLOR_CARD_BG := Color(0.102, 0.184, 0.294)
const COLOR_CARD_SELECTED := Color(0.135, 0.275, 0.425)
const COLOR_ACCENT_CYAN := Color(0.000, 0.831, 1.000)
const COLOR_ACCENT_GOLD := Color(1.000, 0.820, 0.400)
const COLOR_ACCENT_GREEN := Color(0.478, 0.898, 0.510)
const COLOR_ACCENT_RED := Color(0.902, 0.224, 0.275)

var _state: RunState
var _base_ops: BaseOpsManager
var _selected_category: String = "material"
var _selected_manuf_id: String = ""
var _selected_target_base_id: String = ""
var _quantity: int = 1
var _technicians: int = 1
var _ui_initialized: bool = false

var _header_title: Label
var _categories_hbox: HBoxContainer
var _catalog_vbox: VBoxContainer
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
	_categories_hbox = mv.get_node("CategoriesHBox") as HBoxContainer
	_catalog_vbox = mv.get_node("BodyHBox/CatalogScroll/CatalogVBox") as VBoxContainer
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
	_quantity = 1
	var idle: int = _base_ops.get_idle_technicians(_state) if _base_ops != null else 1
	_technicians = maxi(1, mini(2, idle))
	_error_label.text = ""
	visible = true
	_ensure_valid_selection()
	_render()


func close_modal() -> void:
	visible = false


func select_category(cat: String) -> void:
	if CATEGORIES.has(cat):
		_selected_category = cat
		_ensure_valid_selection()
		_render()


func select_blueprint(manuf_id: String) -> void:
	_selected_manuf_id = manuf_id
	_quantity = 1
	_error_label.text = ""
	_render()


func select_target_base(base_id: String) -> void:
	_selected_target_base_id = base_id
	_error_label.text = ""
	_render()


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
	var unlocked: Array[Dictionary] = _base_ops.get_unlocked_manufacturables(_state)
	var first_in_cat: String = ""
	var still_valid: bool = false
	for item: Dictionary in unlocked:
		if str(item.get("category", "")) == _selected_category:
			var mid: String = str(item.get("id", ""))
			if first_in_cat.is_empty():
				first_in_cat = mid
			if mid == _selected_manuf_id:
				still_valid = true
	if not still_valid:
		_selected_manuf_id = first_in_cat


func _render() -> void:
	if _state == null or _base_ops == null:
		return
	_header_title.text = _t("mfg.modal.title")
	_cancel_button.text = _t("dispatch.button.cancel")
	_start_button.text = _t("mfg.modal.start")

	# Categories bar
	_clear_children(_categories_hbox)
	for cat: String in CATEGORIES:
		var cb := Button.new()
		cb.custom_minimum_size = Vector2(0, 32)
		cb.text = _t("mfg.cat." + cat)
		var active: bool = (cat == _selected_category)
		UiButtonStyler.style_chip(cb, active, COLOR_ACCENT_CYAN, 12.0, 5.0)
		cb.pressed.connect(func() -> void:
			_play_sfx("ui_click")
			select_category(cat)
		)
		_categories_hbox.add_child(cb)

	# Blueprint catalog list
	_clear_children(_catalog_vbox)
	var unlocked: Array[Dictionary] = _base_ops.get_unlocked_manufacturables(_state)
	var shown_count: int = 0
	var selected_item: Dictionary = {}

	for item: Dictionary in unlocked:
		if str(item.get("category", "")) != _selected_category:
			continue
		shown_count += 1
		var mid: String = str(item.get("id", ""))
		var is_sel: bool = (mid == _selected_manuf_id)
		if is_sel:
			selected_item = item
		_catalog_vbox.add_child(_build_blueprint_card(item, is_sel))

	if shown_count == 0:
		var el := Label.new()
		el.text = _t("mfg.modal.none_unlocked")
		el.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		el.add_theme_color_override("font_color", Color(0.68, 0.78, 0.90))
		_catalog_vbox.add_child(el)

	_render_configurator(selected_item)


func _build_blueprint_card(item: Dictionary, is_sel: bool) -> Control:
	var mid: String = str(item.get("id", ""))
	var cost: Dictionary = item.get("cost", {}) as Dictionary
	var can_aff: bool = _can_afford(cost, 1)
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(0, 76)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var bg: Color = COLOR_CARD_SELECTED if is_sel else COLOR_CARD_BG
	var bd: Color = COLOR_ACCENT_GOLD if is_sel else (COLOR_ACCENT_CYAN if can_aff else Color(0.32, 0.24, 0.26))
	UiButtonStyler.style_card_button(btn, bg, bd, is_sel, 8)
	btn.pressed.connect(func() -> void:
		_play_sfx("ui_click")
		select_blueprint(mid)
	)

	var m := MarginContainer.new()
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_theme_constant_override("margin_left", 10)
	m.add_theme_constant_override("margin_right", 10)
	m.add_theme_constant_override("margin_top", 8)
	m.add_theme_constant_override("margin_bottom", 8)
	btn.add_child(m)

	var h := HBoxContainer.new()
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_theme_constant_override("separation", 10)
	m.add_child(h)

	var icon_tex: Texture2D = AssetLibrary.get_manufacturable_icon(mid, item)
	if icon_tex != null:
		var it := TextureRect.new()
		it.mouse_filter = Control.MOUSE_FILTER_IGNORE
		it.custom_minimum_size = Vector2(46, 46)
		it.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		it.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		it.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		it.texture = icon_tex
		h.add_child(it)

	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 2)
	h.add_child(v)

	var nm := Label.new()
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	nm.text = _data_str("manufacturable", mid, "name", str(item.get("name", mid)))
	nm.add_theme_font_size_override("font_size", 14)
	nm.add_theme_color_override("font_color", Color.WHITE)
	v.add_child(nm)

	var cost_lbl := Label.new()
	cost_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cost_lbl.text = _format_cost(cost, int(item.get("work_hours", 8)), 1)
	cost_lbl.add_theme_font_size_override("font_size", 11)
	cost_lbl.add_theme_color_override("font_color", COLOR_ACCENT_GREEN if can_aff else COLOR_ACCENT_RED)
	v.add_child(cost_lbl)

	var batch_lbl := Label.new()
	batch_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	batch_lbl.text = _t("mfg.batch_yield", {"qty": maxi(1, int(item.get("batch_quantity", 1)))})
	batch_lbl.add_theme_font_size_override("font_size", 12)
	batch_lbl.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
	h.add_child(batch_lbl)

	var tm: Node = _get_tooltip_manager()
	if tm != null and tm.has_method("bind_control"):
		tm.call("bind_control", btn, func() -> Dictionary:
			return {
				"title": _data_str("manufacturable", mid, "name", str(item.get("name", mid))),
				"summary": _format_cost(cost, int(item.get("work_hours", 8)), 1),
				"details": _data_str("manufacturable", mid, "description", str(item.get("description", ""))),
				"accent_color": COLOR_ACCENT_CYAN,
			}
		)
	return btn


func _render_configurator(item: Dictionary) -> void:
	_clear_children(_config_vbox)
	if item.is_empty():
		_start_button.disabled = true
		var nl := Label.new()
		nl.text = _t("mfg.modal.select_prompt")
		nl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_config_vbox.add_child(nl)
		return

	var mid: String = str(item.get("id", ""))
	var cost: Dictionary = item.get("cost", {}) as Dictionary
	var work_hrs: float = maxf(1.0, float(item.get("work_hours", 8.0)))
	var batch_qty: int = maxi(1, int(item.get("batch_quantity", 1)))
	var idle_techs: int = _base_ops.get_idle_technicians(_state)
	var speed_mult: float = 1.15 if _state.active_global_effects.has("workshop_speed_plus_15_pct") else 1.0

	var title := Label.new()
	title.text = _data_str("manufacturable", mid, "name", str(item.get("name", mid)))
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", COLOR_ACCENT_CYAN)
	_config_vbox.add_child(title)

	var desc := Label.new()
	desc.text = _data_str("manufacturable", mid, "description", str(item.get("description", "")))
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.add_theme_font_size_override("font_size", 12)
	desc.add_theme_color_override("font_color", Color(0.84, 0.91, 1.0))
	_config_vbox.add_child(desc)

	# Quantity stepper
	var q_row := HBoxContainer.new()
	q_row.add_theme_constant_override("separation", 8)
	var q_lbl := Label.new()
	q_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	q_lbl.text = _t("mfg.config.quantity", {"qty": _quantity, "total": _quantity * batch_qty})
	q_row.add_child(q_lbl)
	var q_minus := Button.new()
	q_minus.custom_minimum_size = Vector2(36, 30)
	q_minus.text = "-"
	q_minus.disabled = (_quantity <= 1)
	q_minus.pressed.connect(func() -> void:
		_quantity = maxi(1, _quantity - 1)
		_play_sfx("ui_click")
		_render()
	)
	q_row.add_child(q_minus)
	var q_plus := Button.new()
	q_plus.custom_minimum_size = Vector2(36, 30)
	q_plus.text = "+"
	q_plus.disabled = (_quantity >= 10)
	q_plus.pressed.connect(func() -> void:
		_quantity = mini(10, _quantity + 1)
		_play_sfx("ui_click")
		_render()
	)
	q_row.add_child(q_plus)
	_config_vbox.add_child(q_row)

	# Technicians stepper
	var t_row := HBoxContainer.new()
	t_row.add_theme_constant_override("separation", 8)
	var t_lbl := Label.new()
	t_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t_lbl.text = _t("mfg.config.technicians", {"count": _technicians, "idle": idle_techs})
	t_row.add_child(t_lbl)
	var t_minus := Button.new()
	t_minus.custom_minimum_size = Vector2(36, 30)
	t_minus.text = "-"
	t_minus.disabled = (_technicians <= 1)
	t_minus.pressed.connect(func() -> void:
		_technicians = maxi(1, _technicians - 1)
		_play_sfx("ui_click")
		_render()
	)
	t_row.add_child(t_minus)
	var t_plus := Button.new()
	t_plus.custom_minimum_size = Vector2(36, 30)
	t_plus.text = "+"
	t_plus.disabled = (_technicians >= maxi(1, idle_techs))
	t_plus.pressed.connect(func() -> void:
		_technicians = mini(maxi(1, idle_techs), _technicians + 1)
		_play_sfx("ui_click")
		_render()
	)
	t_row.add_child(t_plus)
	_config_vbox.add_child(t_row)

	var total_cost_lbl := Label.new()
	total_cost_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var aff: bool = _can_afford(cost, _quantity)
	total_cost_lbl.text = _t("mfg.config.total_cost", {"cost": _format_cost(cost, 0, _quantity)})
	total_cost_lbl.add_theme_color_override("font_color", COLOR_ACCENT_GREEN if aff else COLOR_ACCENT_RED)
	_config_vbox.add_child(total_cost_lbl)

	var eta_hrs: float = (work_hrs * float(_quantity)) / maxf(1.0, float(_technicians) * speed_mult)
	var eta_lbl := Label.new()
	eta_lbl.text = _t("mfg.config.eta", {"hours": "%.1f" % eta_hrs})
	eta_lbl.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
	_config_vbox.add_child(eta_lbl)

	var hangar_ok: bool = true
	if str(item.get("category", "")) == "craft":
		var c_stats: Dictionary = item.get("stats", {}) as Dictionary
		var hull_id: String = str(c_stats.get("interceptor_hull_id", ""))
		var is_transport: bool = bool(c_stats.get("is_transport", false))
		if not hull_id.is_empty() or is_transport:
			var h_bases: Array[Dictionary] = _base_ops.get_hangar_bases_status(_state)
			if not h_bases.is_empty():
				var valid_sel: bool = false
				for hb: Dictionary in h_bases:
					if str(hb.get("base_id", "")) == _selected_target_base_id:
						valid_sel = true
						break
				if not valid_sel:
					_selected_target_base_id = str(h_bases[0].get("base_id", "base_hq"))
				var dest_row := HBoxContainer.new()
				dest_row.add_theme_constant_override("separation", 8)
				var dest_lbl := Label.new()
				dest_lbl.text = _t("mfg.config.target_base")
				dest_row.add_child(dest_lbl)
				var dest_opt := OptionButton.new()
				dest_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				var sel_idx: int = 0
				for i: int in range(h_bases.size()):
					var hb: Dictionary = h_bases[i]
					var bid: String = str(hb.get("base_id", ""))
					var bdict: Dictionary = _state.get_base(bid)
					var bname_key: String = str(bdict.get("name_key", ""))
					var bname: String = _t(bname_key, {"num": int(bdict.get("name_num", 1))}) if not bname_key.is_empty() else str(bdict.get("name", bid))
					var label_s: String = "%s (%d/%d)" % [bname, int(hb.get("used_bays", 0)), int(hb.get("max_bays", RunState.PILOTS_PER_HANGAR))] if not hull_id.is_empty() else bname
					dest_opt.add_item(label_s, i)
					if bid == _selected_target_base_id:
						sel_idx = i
				dest_opt.select(sel_idx)
				dest_opt.item_selected.connect(func(idx: int) -> void:
					if idx >= 0 and idx < h_bases.size():
						_selected_target_base_id = str(h_bases[idx].get("base_id", ""))
						_play_sfx("ui_click")
						_render()
				)
				dest_row.add_child(dest_opt)
				_config_vbox.add_child(dest_row)
			else:
				hangar_ok = false
			if not hull_id.is_empty():
				var used_bays: int = _base_ops.get_total_operational_fighters(_state) + _base_ops.get_queued_interceptor_count(_state)
				var cap_bays: int = _base_ops.get_hangar_capacity(_state)
				hangar_ok = hangar_ok and (used_bays + _quantity <= cap_bays)
				var bays_lbl := Label.new()
				bays_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				bays_lbl.text = _t("mfg.config.hangar_bays", {"used": used_bays, "cap": cap_bays})
				if not hangar_ok:
					bays_lbl.text += " — " + _t("base.error.hangar_full")
				bays_lbl.add_theme_color_override("font_color", COLOR_ACCENT_GREEN if hangar_ok else COLOR_ACCENT_RED)
				_config_vbox.add_child(bays_lbl)

	_start_button.disabled = (not aff or idle_techs < _technicians or not hangar_ok)


func _on_start_pressed() -> void:
	if _selected_manuf_id.is_empty() or _state == null or _base_ops == null:
		return
	var res: Dictionary = _base_ops.start_manufacturing(_state, _selected_manuf_id, _quantity, _technicians, _selected_target_base_id)
	if bool(res.get("ok", false)):
		_play_sfx("ui_confirm")
		visible = false
		production_started.emit(str(res.get("order_id", "")))
	else:
		_play_sfx("ui_cancel")
		_error_label.text = _t(str(res.get("reason_key", "geoscape.error.invalid_dispatch")))


func _on_cancel_pressed() -> void:
	_play_sfx("ui_cancel")
	visible = false
	cancelled.emit()


func _can_afford(cost: Dictionary, qty: int) -> bool:
	if _state == null:
		return false
	if _state.credits < int(cost.get("credits", 0)) * qty:
		return false
	for rk: Variant in cost:
		var ks: String = str(rk)
		if ks == "credits":
			continue
		if int(_state.resources.get(ks, 0)) < int(cost[rk]) * qty:
			return false
	return true


func _format_cost(cost: Dictionary, hours: int, qty: int) -> String:
	var parts: Array[String] = []
	var cr: int = int(cost.get("credits", 0)) * qty
	if cr > 0 or parts.is_empty():
		parts.append(_t("base.cost.credits_part", {"amount": cr}))
	for rid: String in RunState.RESOURCE_IDS:
		var amt: int = int(cost.get(rid, 0)) * qty
		if amt > 0:
			parts.append(_t("base.cost.resource_part", {"name": _t("term.resource." + rid, {}, "resource"), "amount": amt}))
	if hours > 0:
		parts.append(_t("base.cost.hours_part", {"hours": hours}))
	return " | ".join(parts)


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


func _data_str(domain: String, record_id: String, field: String, fallback: String) -> String:
	var loc: Node = _get_loc()
	if loc != null and loc.has_method("data_str"):
		return str(loc.call("data_str", domain, record_id, field, fallback))
	return fallback
