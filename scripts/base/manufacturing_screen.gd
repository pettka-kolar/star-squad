# res://scripts/base/manufacturing_screen.gd
# Dedicated Manufacturing Screen (UX Phase 3) with active queue cards, technician allocation,
# speed bonus tooltip, Global Storage overview, and NewProductionModal launcher.
class_name ManufacturingScreen
extends Control

signal navigate_requested(screen_id: String, base_id: String)
signal help_requested
signal options_requested

const COLOR_CARD_BG := Color(0.102, 0.184, 0.294)
const COLOR_ACCENT_CYAN := Color(0.000, 0.831, 1.000)
const COLOR_ACCENT_GOLD := Color(1.000, 0.820, 0.400)
const COLOR_ACCENT_GREEN := Color(0.478, 0.898, 0.510)
const COLOR_ACCENT_RED := Color(0.902, 0.224, 0.275)

const STORAGE_FILTERS: Array[String] = ["resources", "consumable", "weapon", "armor", "fighter_upgrade"]

var _state: RunState
var _base_ops: BaseOpsManager
var _roster: RosterManager
var _selected_base_id: String = "base_hq"
var _storage_filter: String = "resources"
var _ui_initialized: bool = false

var _nav_bar: ManagementNavBar
var _status_label: Label
var _header_title: Label
var _techs_summary_label: Label
var _speed_bonus_label: Label
var _hire_tech_button: Button
var _new_prod_button: Button
var _orders_vbox: VBoxContainer
var _storage_header: Label
var _filters_hbox: HBoxContainer
var _storage_vbox: VBoxContainer
var _new_prod_modal: NewProductionModal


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

	var lh: HBoxContainer = root_vbox.get_node("BodyHBox/LeftPanel/LeftMargin/LeftVBox/WorkshopHeaderHBox") as HBoxContainer
	_header_title = lh.get_node("HeaderTitle") as Label
	_techs_summary_label = lh.get_node("TechsSummaryLabel") as Label
	_speed_bonus_label = lh.get_node("SpeedBonusLabel") as Label
	_hire_tech_button = lh.get_node("HireTechButton") as Button
	_new_prod_button = lh.get_node("NewProductionButton") as Button
	_orders_vbox = root_vbox.get_node("BodyHBox/LeftPanel/LeftMargin/LeftVBox/OrdersScroll/OrdersVBox") as VBoxContainer

	var rv: VBoxContainer = root_vbox.get_node("BodyHBox/RightPanel/RightMargin/RightVBox") as VBoxContainer
	_storage_header = rv.get_node("StorageHeader") as Label
	_filters_hbox = rv.get_node("FiltersHBox") as HBoxContainer
	_storage_vbox = rv.get_node("StorageScroll/StorageVBox") as VBoxContainer
	_new_prod_modal = $NewProductionModal as NewProductionModal

	_nav_bar.navigate_requested.connect(func(sid: String) -> void: navigate_requested.emit(sid, _selected_base_id))
	_nav_bar.base_changed.connect(func(bid: String) -> void:
		_selected_base_id = bid
		refresh_all()
	)
	_nav_bar.help_requested.connect(func() -> void: help_requested.emit())
	_nav_bar.options_requested.connect(func() -> void: options_requested.emit())
	_hire_tech_button.pressed.connect(_on_hire_tech_pressed)
	_new_prod_button.pressed.connect(open_new_production_modal)
	_new_prod_modal.production_started.connect(func(_oid: String) -> void: refresh_all())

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
	_new_prod_modal.close_modal()
	refresh_all()


func has_open_modal() -> bool:
	return _new_prod_modal != null and _new_prod_modal.visible


func open_new_production_modal() -> void:
	_ensure_ui_initialized()
	_play_sfx("ui_click")
	_new_prod_modal.open_modal(_state, _base_ops)


func get_new_production_modal() -> NewProductionModal:
	_ensure_ui_initialized()
	return _new_prod_modal


func get_header_title_text() -> String:
	_ensure_ui_initialized()
	return _header_title.text


func get_workshop_section_titles() -> Array[String]:
	return [_t("mfg.cat.material")]


func format_cost_line(cost: Dictionary, hours: int, qty: int = 1) -> String:
	var mult: int = maxi(1, qty)
	var parts: Array[String] = []
	var cr: int = int(cost.get("credits", 0)) * mult
	if cr > 0 or parts.is_empty():
		parts.append(_t("base.cost.credits_part", {"amount": cr}))
	for res_id: String in RunState.RESOURCE_IDS:
		var amt: int = int(cost.get(res_id, 0)) * mult
		if amt > 0:
			parts.append(_t("base.cost.resource_part", {
				"name": _t("term.resource." + res_id, {}, "resource"),
				"amount": amt,
			}))
	if hours > 0:
		parts.append(_t("base.cost.hours_part", {"hours": hours}))
	return " | ".join(parts)


func get_tutorial_spotlight(target_id: String) -> Control:
	_ensure_ui_initialized()
	match target_id:
		"tabs":
			return _nav_bar
		"manufacturing_panel":
			return $OuterMargin/RootVBox/BodyHBox/LeftPanel
		_:
			return null


func refresh_all() -> void:
	_ensure_ui_initialized()
	if _state == null or _base_ops == null:
		return
	_nav_bar.setup(_state, "manufacturing", _selected_base_id)
	_refresh_workshop_header()
	_refresh_orders()
	_refresh_storage_panel()


func _on_locale_changed(_locale_code: String) -> void:
	if _state != null:
		refresh_all()


func _refresh_workshop_header() -> void:
	_header_title.text = _t("mfg.title")
	var idle: int = _base_ops.get_idle_technicians(_state)
	var cap: int = _base_ops.get_technician_capacity(_state)
	_techs_summary_label.text = _t("mfg.header.technicians", {"idle": idle, "total": _state.technicians, "cap": cap})
	var has_bonus: bool = _state.active_global_effects.has("workshop_speed_plus_15_pct")
	_speed_bonus_label.visible = has_bonus
	if has_bonus:
		_speed_bonus_label.text = _t("mfg.header.speed_bonus")
		var tm: Node = _get_tooltip_manager()
		if tm != null and tm.has_method("bind_control"):
			tm.call("bind_control", _speed_bonus_label, func() -> Dictionary:
				return {
					"title": _t("mfg.header.speed_bonus"),
					"summary": _t("mfg.tooltip.speed_summary"),
					"details": _t("mfg.tooltip.speed_details"),
					"accent_color": COLOR_ACCENT_GREEN,
				}
			)
	_hire_tech_button.text = _t("mfg.button.hire_tech", {"cost": RunState.TECHNICIAN_HIRE_COST})
	_hire_tech_button.disabled = (_state.technicians >= cap or _state.credits < RunState.TECHNICIAN_HIRE_COST)
	_new_prod_button.text = _t("mfg.button.new_production")


func _refresh_orders() -> void:
	_clear_children(_orders_vbox)
	if _state.manufacturing_queue.is_empty():
		var card := _make_card(Color(0.28, 0.48, 0.72))
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 10)
		var lbl := Label.new()
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.text = _t("mfg.empty_queue")
		lbl.add_theme_font_size_override("font_size", 15)
		lbl.add_theme_color_override("font_color", Color(0.76, 0.86, 0.98))
		v.add_child(lbl)
		var cta := Button.new()
		cta.custom_minimum_size = Vector2(240, 44)
		cta.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		cta.text = _t("mfg.button.new_production")
		cta.pressed.connect(open_new_production_modal)
		v.add_child(cta)
		card.add_child(_wrap_margin(v, 20, 24))
		_orders_vbox.add_child(card)
		return

	var gd: Node = _get_game_data()
	var speed_mult: float = 1.15 if _state.active_global_effects.has("workshop_speed_plus_15_pct") else 1.0
	var idle: int = _base_ops.get_idle_technicians(_state)

	for order: Dictionary in _state.manufacturing_queue:
		var oid: String = str(order.get("order_id", ""))
		var mid: String = str(order.get("manuf_id", ""))
		var mdef: Dictionary = gd.call("get_manufacturable", mid) as Dictionary if gd != null else {}
		var techs: int = int(order.get("technicians", 0))
		var prog: float = float(order.get("progress_hours", 0.0))
		var work_hrs: float = maxf(1.0, float(order.get("work_hours", 8.0)))
		var rem_qty: int = int(order.get("remaining_qty", 1))
		var batch_qty: int = maxi(1, int(order.get("batch_quantity", 1)))
		var rem_hrs: float = maxf(0.0, (work_hrs - prog) / maxf(0.01, float(maxi(1, techs)) * speed_mult))

		var card := _make_card(COLOR_ACCENT_CYAN)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)

		var tex: Texture2D = AssetLibrary.get_manufacturable_icon(mid, mdef)
		if tex != null:
			var it := TextureRect.new()
			it.custom_minimum_size = Vector2(56, 56)
			it.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			it.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			it.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			it.texture = tex
			h.add_child(it)

		var v := VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.add_theme_constant_override("separation", 4)
		h.add_child(v)

		var top_r := HBoxContainer.new()
		var nm := Label.new()
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nm.text = _data_str("manufacturable", mid, "name", str(mdef.get("name", mid)))
		nm.add_theme_font_size_override("font_size", 16)
		nm.add_theme_color_override("font_color", Color.WHITE)
		top_r.add_child(nm)

		var q_lbl := Label.new()
		q_lbl.text = _t("mfg.order.remaining", {"rem": rem_qty, "batch": batch_qty})
		q_lbl.add_theme_font_size_override("font_size", 13)
		q_lbl.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
		top_r.add_child(q_lbl)
		v.add_child(top_r)

		var bar := ProgressBar.new()
		bar.min_value = 0.0
		bar.max_value = work_hrs
		bar.value = clampf(prog, 0.0, work_hrs)
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(0, 14)
		bar.add_theme_stylebox_override("background", _make_box(Color(0.05, 0.10, 0.18), Color(0.24, 0.36, 0.52), 1, 4))
		bar.add_theme_stylebox_override("fill", _make_box(COLOR_ACCENT_GREEN, COLOR_ACCENT_GREEN.lightened(0.2), 0, 4))
		v.add_child(bar)

		var bot_r := HBoxContainer.new()
		bot_r.add_theme_constant_override("separation", 8)
		var eta_l := Label.new()
		eta_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		eta_l.text = _t("mfg.order.eta", {"hours": "%.1f" % rem_hrs, "techs": techs}) if techs > 0 else _t("mfg.order.paused")
		eta_l.add_theme_font_size_override("font_size", 12)
		eta_l.add_theme_color_override("font_color", COLOR_ACCENT_CYAN if techs > 0 else COLOR_ACCENT_GOLD)
		bot_r.add_child(eta_l)

		var m_btn := Button.new()
		m_btn.custom_minimum_size = Vector2(32, 28)
		m_btn.text = "-"
		m_btn.disabled = (techs <= 0)
		m_btn.pressed.connect(func() -> void:
			_base_ops.adjust_manufacturing_technicians(_state, oid, techs - 1)
			_play_sfx("ui_click")
			refresh_all()
		)
		bot_r.add_child(m_btn)

		var p_btn := Button.new()
		p_btn.custom_minimum_size = Vector2(32, 28)
		p_btn.text = "+"
		p_btn.disabled = (idle <= 0)
		p_btn.pressed.connect(func() -> void:
			_base_ops.adjust_manufacturing_technicians(_state, oid, techs + 1)
			_play_sfx("ui_click")
			refresh_all()
		)
		bot_r.add_child(p_btn)

		var c_btn := Button.new()
		c_btn.custom_minimum_size = Vector2(128, 28)
		c_btn.text = _t("mfg.button.cancel_refund")
		c_btn.pressed.connect(func() -> void:
			_base_ops.cancel_manufacturing(_state, oid)
			_play_sfx("ui_cancel")
			refresh_all()
		)
		bot_r.add_child(c_btn)
		v.add_child(bot_r)

		card.add_child(_wrap_margin(h, 12, 10))
		_orders_vbox.add_child(card)


func _refresh_storage_panel() -> void:
	_storage_header.text = _t("mfg.header.storage")
	_clear_children(_filters_hbox)
	for fid: String in STORAGE_FILTERS:
		var fb := Button.new()
		fb.custom_minimum_size = Vector2(0, 26)
		fb.text = _t("mfg.filter." + fid)
		var active: bool = (_storage_filter == fid)
		UiButtonStyler.style_chip(fb, active, COLOR_ACCENT_CYAN, 10.0, 4.0)
		fb.pressed.connect(func() -> void:
			_storage_filter = fid
			_play_sfx("ui_click")
			_refresh_storage_panel()
		)
		_filters_hbox.add_child(fb)

	_clear_children(_storage_vbox)
	var tm: Node = _get_tooltip_manager()
	if _storage_filter == "resources":
		for rid: String in ["credits"] + RunState.RESOURCE_IDS:
			var amt: int = _state.credits if rid == "credits" else int(_state.resources.get(rid, 0))
			var row := _make_storage_row(_t("term.resource." + rid, {}, "resource"), amt, AssetLibrary.get_resource_icon(rid))
			if tm != null and tm.has_method("bind_control"):
				tm.call("bind_control", row, func() -> Dictionary:
					return {
						"title": _t("term.resource." + rid, {}, "resource"),
						"summary": _t("tooltip.resource.summary", {"amount": amt}),
						"details": _t("tooltip.resource.details." + rid),
						"accent_color": COLOR_ACCENT_GOLD if rid == "credits" else COLOR_ACCENT_CYAN,
					}
				)
			_storage_vbox.add_child(row)
		return

	var gd: Node = _get_game_data()
	var keys: Array = _state.storage.keys()
	keys.sort()
	var shown: int = 0
	for raw_mid: Variant in keys:
		var mid: String = str(raw_mid)
		var qty: int = int(_state.storage.get(mid, 0))
		if qty <= 0:
			continue
		var mdef: Dictionary = gd.call("get_manufacturable", mid) as Dictionary if gd != null else {}
		if str(mdef.get("category", "")) != _storage_filter:
			continue
		var name_s: String = _data_str("manufacturable", mid, "name", str(mdef.get("name", mid)))
		var row := _make_storage_row(name_s, qty, AssetLibrary.get_manufacturable_icon(mid, mdef))
		if tm != null and tm.has_method("bind_control"):
			tm.call("bind_control", row, func() -> Dictionary:
				return {
					"title": name_s,
					"summary": _t("tooltip.resource.summary", {"amount": qty}),
					"details": _data_str("manufacturable", mid, "description", str(mdef.get("description", ""))),
					"accent_color": COLOR_ACCENT_CYAN,
				}
			)
		_storage_vbox.add_child(row)
		shown += 1
	if shown == 0:
		var el := Label.new()
		el.text = _t("soldiers.storage_empty")
		el.add_theme_font_size_override("font_size", 12)
		el.add_theme_color_override("font_color", Color(0.62, 0.74, 0.88))
		_storage_vbox.add_child(el)


func _make_storage_row(item_name: String, qty: int, icon_tex: Texture2D) -> Control:
	var card := _make_card(Color(0.24, 0.42, 0.62))
	card.mouse_filter = Control.MOUSE_FILTER_PASS
	var h := HBoxContainer.new()
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_theme_constant_override("separation", 8)
	if icon_tex != null:
		var it := TextureRect.new()
		it.mouse_filter = Control.MOUSE_FILTER_IGNORE
		it.custom_minimum_size = Vector2(26, 26)
		it.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		it.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		it.texture = icon_tex
		h.add_child(it)
	var nl := Label.new()
	nl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nl.text = item_name
	nl.add_theme_font_size_override("font_size", 12)
	h.add_child(nl)
	var ql := Label.new()
	ql.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ql.text = str(qty)
	ql.add_theme_font_size_override("font_size", 13)
	ql.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
	h.add_child(ql)
	card.add_child(_wrap_margin(h, 8, 6))
	return card


func _on_hire_tech_pressed() -> void:
	var res: Dictionary = _base_ops.hire_technician(_state)
	_play_sfx("ui_confirm" if bool(res.get("ok", false)) else "ui_cancel")
	if not bool(res.get("ok", false)):
		_status_label.text = _t(str(res.get("reason_key", "geoscape.error.not_enough_credits")))
		_status_label.visible = true
	else:
		_status_label.visible = false
	refresh_all()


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
