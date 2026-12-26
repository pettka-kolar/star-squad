# res://scripts/base/interceptors_screen.gd
# Dedicated Interceptors & Pilots Screen (UX Phase 2) with tactile drag-and-drop
# Pilot assignment slot, 3 Fighter Upgrade Pod slots, Pilot XP upgrades, and Hangar tray.
class_name InterceptorsScreen
extends Control

signal navigate_requested(screen_id: String, base_id: String)
signal help_requested
signal options_requested

const COLOR_CARD_BG := Color(0.102, 0.184, 0.294)
const COLOR_CARD_SELECTED := Color(0.135, 0.275, 0.425)
const COLOR_ACCENT_CYAN := Color(0.000, 0.831, 1.000)
const COLOR_ACCENT_GOLD := Color(1.000, 0.820, 0.400)
const COLOR_ACCENT_GREEN := Color(0.478, 0.898, 0.510)
const COLOR_ACCENT_RED := Color(0.902, 0.224, 0.275)

const MAX_POD_SLOTS: int = 3

var _state: RunState
var _base_ops: BaseOpsManager
var _roster: RosterManager
var _selected_base_id: String = "base_hq"
var _selected_fighter_id: String = ""
var _tray_tab: String = "upgrades" # upgrades | pilots
var _ui_initialized: bool = false

var _nav_bar: ManagementNavBar
var _status_label: Label
var _hangar_vbox: VBoxContainer
var _craft_header: Label
var _craft_list: VBoxContainer
var _recruit_pilot_button: Button
var _build_fighter_button: Button
var _inventory_tray: InventoryDropTray
var _tray_header: Label
var _tabs_hbox: HBoxContainer
var _tray_hint: Label
var _tray_items_hbox: HBoxContainer

var _pilot_slot: EquipmentDropSlot
var _pod_slots: Array[EquipmentDropSlot] = []
var _fighter_buttons: Array[Button] = []
var _inventory_tiles: Array[InventoryItemTile] = []
var _confirm_decommission_fighter_id: String = ""
var _decommission_button: Button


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
	_hangar_vbox = root_vbox.get_node("MiddleHBox/HangarPanel/HangarMargin/HangarScroll/HangarVBox") as VBoxContainer
	_craft_header = root_vbox.get_node("MiddleHBox/CraftPanel/CraftMargin/CraftVBox/CraftHeader") as Label
	_craft_list = root_vbox.get_node("MiddleHBox/CraftPanel/CraftMargin/CraftVBox/CraftScroll/CraftList") as VBoxContainer
	_recruit_pilot_button = root_vbox.get_node("MiddleHBox/CraftPanel/CraftMargin/CraftVBox/ActionsBox/RecruitPilotButton") as Button
	_build_fighter_button = root_vbox.get_node("MiddleHBox/CraftPanel/CraftMargin/CraftVBox/ActionsBox/BuildFighterButton") as Button
	_inventory_tray = root_vbox.get_node("InventoryTray") as InventoryDropTray
	_tray_header = root_vbox.get_node("InventoryTray/TrayMargin/TrayVBox/TrayHeaderHBox/TrayHeader") as Label
	_tabs_hbox = root_vbox.get_node("InventoryTray/TrayMargin/TrayVBox/TrayHeaderHBox/TabsHBox") as HBoxContainer
	_tray_hint = root_vbox.get_node("InventoryTray/TrayMargin/TrayVBox/TrayHeaderHBox/TrayHint") as Label
	_tray_items_hbox = root_vbox.get_node("InventoryTray/TrayMargin/TrayVBox/TrayScroll/TrayItemsHBox") as HBoxContainer

	_nav_bar.navigate_requested.connect(func(sid: String) -> void: navigate_requested.emit(sid, _selected_base_id))
	_nav_bar.base_changed.connect(func(bid: String) -> void:
		_selected_base_id = bid
		_confirm_decommission_fighter_id = ""
		_ensure_valid_fighter()
		refresh_all()
	)
	_nav_bar.help_requested.connect(func() -> void: help_requested.emit())
	_nav_bar.options_requested.connect(func() -> void: options_requested.emit())

	_recruit_pilot_button.pressed.connect(_on_recruit_pilot_pressed)
	_build_fighter_button.pressed.connect(func() -> void:
		_play_sfx("ui_click")
		navigate_requested.emit("manufacturing", _selected_base_id)
	)
	_inventory_tray.slot_item_unequipped.connect(_on_tray_unequip)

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
	_confirm_decommission_fighter_id = ""
	_status_label.visible = false
	_ensure_valid_fighter()
	refresh_all()


func get_decommission_button() -> Button:
	return _decommission_button


func get_selected_fighter_id() -> String:
	return _selected_fighter_id


func get_pilot_slot() -> EquipmentDropSlot:
	return _pilot_slot


func get_pod_slots() -> Array[EquipmentDropSlot]:
	return _pod_slots.duplicate()


func get_fighter_buttons() -> Array[Button]:
	return _fighter_buttons.duplicate()


func set_tray_tab(tab_id: String) -> void:
	if tab_id in ["upgrades", "pilots"]:
		_tray_tab = tab_id
		if _state != null:
			_refresh_inventory_tray()


func get_tutorial_spotlight(target_id: String) -> Control:
	_ensure_ui_initialized()
	match target_id:
		"tabs":
			return _nav_bar
		"hangar_panel":
			return $OuterMargin/RootVBox/MiddleHBox/HangarPanel
		"inventory_tray":
			return $OuterMargin/RootVBox/InventoryTray
		_:
			return null


func refresh_all() -> void:
	_ensure_ui_initialized()
	if _state == null or _roster == null:
		return
	if _state.get_base(_selected_base_id).is_empty() and not _state.bases.is_empty():
		_selected_base_id = str(_state.bases[0]["id"])
	_ensure_valid_fighter()

	_nav_bar.setup(_state, "interceptors", _selected_base_id)
	_refresh_craft_list()
	_refresh_hangar_view()
	_refresh_inventory_tray()


func _ensure_valid_fighter() -> void:
	if _state == null:
		_selected_fighter_id = ""
		return
	if not _selected_fighter_id.is_empty():
		var cur: Dictionary = _state.get_fighter(_selected_fighter_id)
		if not cur.is_empty() and str(cur.get("base_id", "")) == _selected_base_id:
			return
	for f: Dictionary in _state.fighters:
		if str(f.get("base_id", "")) == _selected_base_id:
			_selected_fighter_id = str(f.get("id", ""))
			return
	_selected_fighter_id = str(_state.fighters[0].get("id", "")) if not _state.fighters.is_empty() else ""


func _on_locale_changed(_locale_code: String) -> void:
	if _state != null:
		refresh_all()


func _show_feedback(result: Dictionary, ok_key: String = "") -> void:
	if bool(result.get("ok", false)):
		if not ok_key.is_empty():
			_status_label.text = _t(ok_key)
			_status_label.add_theme_color_override("font_color", COLOR_ACCENT_GREEN)
			_status_label.visible = true
		else:
			_status_label.visible = false
	else:
		_status_label.text = _t(str(result.get("reason_key", "geoscape.error.invalid_dispatch")))
		_status_label.add_theme_color_override("font_color", COLOR_ACCENT_RED)
		_status_label.visible = true


# ------------------------------------------------------------------------------
# Right Column: Fighters, Transports & Quick Actions
# ------------------------------------------------------------------------------

func _refresh_craft_list() -> void:
	var stationed_fighters: Array[Dictionary] = []
	for f: Dictionary in _state.fighters:
		if str(f.get("base_id", "")) == _selected_base_id:
			stationed_fighters.append(f)
	var pilot_cap: int = _roster.get_base_pilot_capacity(_state, _selected_base_id)
	var pilot_count: int = 0
	for p: Dictionary in _state.pilots:
		if str(p.get("base_id", "")) == _selected_base_id:
			pilot_count += 1

	var active_fighter_count: int = _roster.get_base_fighter_count(_state, _selected_base_id, false)
	var fighter_cap: int = _roster.get_base_fighter_capacity(_state, _selected_base_id)
	_craft_header.text = _t("interceptors.header.list_cap", {"count": active_fighter_count, "cap": fighter_cap})
	_clear_children(_craft_list)
	_fighter_buttons.clear()

	for f: Dictionary in stationed_fighters:
		var fid: String = str(f.get("id", ""))
		var is_sel: bool = (fid == _selected_fighter_id)
		var hp: int = int(f.get("hp", 0))
		var max_hp: int = maxi(1, int(f.get("max_hp", 10)))
		var st: String = str(f.get("status", "ready"))
		var pid: String = str(f.get("pilot_id", ""))
		var pilot: Dictionary = _state.get_pilot(pid) if not pid.is_empty() else {}

		var btn := Button.new()
		btn.custom_minimum_size = Vector2(0, 74)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var bg: Color = COLOR_CARD_SELECTED if is_sel else COLOR_CARD_BG
		var bd: Color = COLOR_ACCENT_GOLD if is_sel else (COLOR_ACCENT_GREEN if st == "ready" else COLOR_ACCENT_CYAN)
		UiButtonStyler.style_card_button(btn, bg, bd, is_sel, 8)
		btn.pressed.connect(func() -> void:
			_play_sfx("ui_click")
			if _selected_fighter_id != fid:
				_confirm_decommission_fighter_id = ""
			_selected_fighter_id = fid
			refresh_all()
		)

		var m := MarginContainer.new()
		m.set_anchors_preset(Control.PRESET_FULL_RECT)
		m.mouse_filter = Control.MOUSE_FILTER_IGNORE
		m.add_theme_constant_override("margin_left", 8)
		m.add_theme_constant_override("margin_right", 8)
		m.add_theme_constant_override("margin_top", 6)
		m.add_theme_constant_override("margin_bottom", 6)
		btn.add_child(m)

		var h := HBoxContainer.new()
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_theme_constant_override("separation", 8)
		m.add_child(h)

		var ptex: Texture2D = AssetLibrary.get_pilot_portrait(pid) if not pilot.is_empty() else AssetLibrary.get_geoscape_icon("interceptor")
		if ptex != null:
			var pt := TextureRect.new()
			pt.mouse_filter = Control.MOUSE_FILTER_IGNORE
			pt.custom_minimum_size = Vector2(46, 46)
			pt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			pt.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			pt.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			pt.texture = ptex
			if st == "destroyed":
				pt.modulate = Color(0.45, 0.45, 0.52, 0.65)
			h.add_child(pt)

		var v := VBoxContainer.new()
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		v.add_theme_constant_override("separation", 2)
		h.add_child(v)

		var f_name: String = _get_fighter_display_name(f)
		var nl := Label.new()
		nl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		nl.text = f_name
		nl.add_theme_font_size_override("font_size", 14)
		nl.add_theme_color_override("font_color", Color.WHITE)
		v.add_child(nl)

		var sub := Label.new()
		sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var p_label: String = str(pilot.get("name", "")) if not pilot.is_empty() else _t("dispatch.no_pilot_short")
		sub.text = _t("interceptors.list_line", {
			"status": _t("geoscape.craft_status." + st),
			"pilot": p_label,
		})
		sub.add_theme_font_size_override("font_size", 10)
		sub.add_theme_color_override("font_color", COLOR_ACCENT_GREEN if st == "ready" else COLOR_ACCENT_GOLD)
		v.add_child(sub)

		var hp_bar := ProgressBar.new()
		hp_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hp_bar.min_value = 0.0
		hp_bar.max_value = float(max_hp)
		hp_bar.value = float(hp)
		hp_bar.show_percentage = false
		hp_bar.custom_minimum_size = Vector2(0, 6)
		var fcol: Color = COLOR_ACCENT_GREEN if hp > max_hp * 0.6 else (COLOR_ACCENT_GOLD if hp > max_hp * 0.3 else COLOR_ACCENT_RED)
		hp_bar.add_theme_stylebox_override("background", _make_box(Color(0.05, 0.10, 0.18), Color(0.20, 0.32, 0.48), 1, 2))
		hp_bar.add_theme_stylebox_override("fill", _make_box(fcol, fcol, 0, 2))
		v.add_child(hp_bar)

		_craft_list.add_child(btn)
		_fighter_buttons.append(btn)

	# Transport & special craft status summary
	var tr_hdr := Label.new()
	tr_hdr.text = _t("interceptors.header.support_craft")
	tr_hdr.add_theme_font_size_override("font_size", 12)
	tr_hdr.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
	_craft_list.add_child(tr_hdr)

	for transport: Dictionary in _state.transports:
		if str(transport.get("base_id", "")) != _selected_base_id:
			continue
		var tr_card := _make_card(Color(0.28, 0.56, 0.78))
		var tr_v := VBoxContainer.new()
		tr_v.add_theme_constant_override("separation", 4)
		var tl := Label.new()
		var tnk: String = str(transport.get("name_key", ""))
		var tname: String = _t(tnk) if not tnk.is_empty() else str(transport.get("name", ""))
		var tr_st: String = str(transport.get("status", "ready"))
		tl.text = _t("interceptors.transport_line", {
			"name": tname,
			"status": _t("base.status.in_transit") if tr_st == "transferring" else _t("geoscape.craft_status." + tr_st),
		})
		tl.add_theme_font_size_override("font_size", 11)
		tr_v.add_child(tl)
		if _state.bases.size() > 1 and tr_st == "ready":
			var tr_id: String = str(transport.get("id", ""))
			for ob: Dictionary in _state.bases:
				var ob_id: String = str(ob.get("id", ""))
				if ob_id != _selected_base_id and (ob.get("facilities", []) as Array).has("pilot_hangar"):
					var onk: String = str(ob.get("name_key", ""))
					var oname: String = _t(onk, {"num": int(ob.get("name_num", 1))}) if not onk.is_empty() else str(ob.get("name", ob_id))
					var xb := Button.new()
					xb.custom_minimum_size = Vector2(0, 24)
					xb.text = _t("base.button.transfer_to", {"base": oname})
					xb.pressed.connect(func() -> void:
						var xr: Dictionary = _roster.start_transfer(_state, "transport", tr_id, ob_id)
						_play_sfx("ui_confirm" if bool(xr.get("ok", false)) else "ui_cancel")
						_show_feedback(xr)
						refresh_all()
					)
					tr_v.add_child(xb)
					break
		tr_card.add_child(_wrap_margin(tr_v, 8, 6))
		_craft_list.add_child(tr_card)

	if _state.built_special_craft.has("star_breacher_shuttle"):
		var sb_card := _make_card(COLOR_ACCENT_GOLD)
		var sl := Label.new()
		sl.text = _t("interceptors.special_shuttle_ready")
		sl.add_theme_font_size_override("font_size", 11)
		sl.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
		sb_card.add_child(_wrap_margin(sl, 8, 6))
		_craft_list.add_child(sb_card)

	_recruit_pilot_button.text = _t("interceptors.button.recruit_pilot", {
		"cost": RunState.PILOT_HIRE_COST,
		"count": pilot_count,
		"cap": pilot_cap,
	})
	_recruit_pilot_button.disabled = (pilot_count >= pilot_cap or _state.credits < RunState.PILOT_HIRE_COST)
	_build_fighter_button.text = _t("interceptors.button.build_fighter")


func _on_recruit_pilot_pressed() -> void:
	var res: Dictionary = _roster.recruit_pilot(_state, _selected_base_id)
	_play_sfx("ui_confirm" if bool(res.get("ok", false)) else "ui_cancel")
	_show_feedback(res)
	refresh_all()


func _on_decommission_pressed() -> void:
	var fighter: Dictionary = _state.get_fighter(_selected_fighter_id)
	if fighter.is_empty():
		return
	var st: String = str(fighter.get("status", "ready"))
	if st in ["intercepting", "engaged", "returning"]:
		return
	var is_destroyed: bool = (st == "destroyed" or int(fighter.get("hp", 0)) <= 0)
	var fname: String = _get_fighter_display_name(fighter)
	if not is_destroyed and _confirm_decommission_fighter_id != _selected_fighter_id:
		_confirm_decommission_fighter_id = _selected_fighter_id
		_play_sfx("ui_click")
		_status_label.text = _t("interceptors.feedback.confirm_decommission", {
			"fighter": fname,
			"credits": _roster.get_fighter_salvage_value(fighter),
		})
		_status_label.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
		_status_label.visible = true
		refresh_all()
		return

	var res: Dictionary = _roster.decommission_fighter(_state, _selected_fighter_id)
	_confirm_decommission_fighter_id = ""
	if bool(res.get("ok", false)):
		_play_sfx("ui_confirm")
		var was_dest: bool = bool(res.get("was_destroyed", false))
		if was_dest:
			_status_label.text = _t("interceptors.feedback.wreck_cleared", {"fighter": fname})
		else:
			var ret_pods: Array = res.get("returned_upgrades", []) as Array
			_status_label.text = _t("interceptors.feedback.decommissioned", {
				"fighter": fname,
				"credits": int(res.get("refund_credits", 0)),
				"pods": ret_pods.size(),
			})
		_status_label.add_theme_color_override("font_color", COLOR_ACCENT_GREEN)
		_status_label.visible = true
		_ensure_valid_fighter()
		refresh_all()
	else:
		_play_sfx("ui_cancel")
		_show_feedback(res)


# ------------------------------------------------------------------------------
# Main Area: Selected Fighter Header, Pilot Slot & Upgrade Pod Slots
# ------------------------------------------------------------------------------

func _refresh_hangar_view() -> void:
	_clear_children(_hangar_vbox)
	_pilot_slot = null
	_decommission_button = null
	_pod_slots.clear()

	var fighter: Dictionary = _state.get_fighter(_selected_fighter_id)
	if fighter.is_empty():
		var empty_card := _make_card(Color(0.28, 0.44, 0.62))
		var empty_lbl := Label.new()
		empty_lbl.text = _t("interceptors.hangar_empty")
		empty_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty_lbl.add_theme_font_size_override("font_size", 14)
		empty_lbl.add_theme_color_override("font_color", Color(0.68, 0.80, 0.92))
		empty_card.add_child(_wrap_margin(empty_lbl, 14, 14))
		_hangar_vbox.add_child(empty_card)
		return

	var hp: int = int(fighter.get("hp", 0))
	var max_hp: int = maxi(1, int(fighter.get("max_hp", 10)))
	var st: String = str(fighter.get("status", "ready"))
	var is_editable: bool = not (st in ["intercepting", "engaged", "returning", "destroyed"])
	var pid: String = str(fighter.get("pilot_id", ""))
	var pilot: Dictionary = _state.get_pilot(pid) if not pid.is_empty() else {}
	var upgrades: Array = fighter.get("upgrades", []) as Array

	# 1. Fighter Header Card
	var hdr_card := _make_card(COLOR_ACCENT_CYAN)
	var hdr_h := HBoxContainer.new()
	hdr_h.add_theme_constant_override("separation", 16)

	var hid: String = str(fighter.get("hull_id", "sky_dart_mk1"))
	var gd_hdr: Node = _get_game_data()
	var hull_spec: Dictionary = gd_hdr.call("get_interceptor_hull", hid) as Dictionary if (gd_hdr != null and gd_hdr.has_method("get_interceptor_hull")) else {}
	var max_pod_slots: int = _roster.get_fighter_upgrade_slots(fighter) if _roster != null else maxi(1, int(hull_spec.get("upgrade_slots", 1)))
	var ftex: Texture2D = AssetLibrary.get_interceptor_icon(hid)
	if ftex != null:
		var ft := TextureRect.new()
		ft.custom_minimum_size = Vector2(112, 112)
		ft.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		ft.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ft.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ft.texture = ftex
		hdr_h.add_child(ft)

	var h_info := VBoxContainer.new()
	h_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h_info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h_info.add_theme_constant_override("separation", 6)
	hdr_h.add_child(h_info)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 12)
	h_info.add_child(title_row)

	var f_name_lbl := Label.new()
	f_name_lbl.text = _get_fighter_display_name(fighter)
	f_name_lbl.add_theme_font_size_override("font_size", 24)
	f_name_lbl.add_theme_color_override("font_color", Color.WHITE)
	title_row.add_child(f_name_lbl)

	var st_lbl := Label.new()
	st_lbl.text = _t("geoscape.craft_status." + st)
	st_lbl.add_theme_font_size_override("font_size", 14)
	st_lbl.add_theme_color_override("font_color", COLOR_ACCENT_GREEN if st == "ready" else COLOR_ACCENT_GOLD)
	title_row.add_child(st_lbl)

	var hull_badge := Label.new()
	var hull_name: String = _data_str("interceptor_hull", hid, "name", str(hull_spec.get("name", hid)))
	var spd_mult: float = float(hull_spec.get("speed_multiplier", 1.0))
	var hull_dr: int = int(hull_spec.get("damage_reduction", 0))
	hull_badge.text = _t("interceptors.hull_stats_badge", {
		"hull": hull_name,
		"speed": "%.2f" % spd_mult,
		"armor": hull_dr,
	})
	hull_badge.add_theme_font_size_override("font_size", 12)
	hull_badge.add_theme_color_override("font_color", COLOR_ACCENT_CYAN)
	h_info.add_child(hull_badge)

	var hp_row := HBoxContainer.new()
	hp_row.add_theme_constant_override("separation", 8)
	h_info.add_child(hp_row)
	var hp_bar := ProgressBar.new()
	hp_bar.min_value = 0.0
	hp_bar.max_value = float(max_hp)
	hp_bar.value = float(hp)
	hp_bar.show_percentage = false
	hp_bar.custom_minimum_size = Vector2(220, 14)
	hp_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var hp_col: Color = COLOR_ACCENT_GREEN if hp > max_hp * 0.6 else (COLOR_ACCENT_GOLD if hp > max_hp * 0.3 else COLOR_ACCENT_RED)
	hp_bar.add_theme_stylebox_override("background", _make_box(Color(0.05, 0.10, 0.18), Color(0.24, 0.36, 0.52), 1, 4))
	hp_bar.add_theme_stylebox_override("fill", _make_box(hp_col, hp_col.lightened(0.2), 0, 4))
	hp_row.add_child(hp_bar)
	var hp_lbl := Label.new()
	hp_lbl.text = _t("intercept.fighter_hp", {"hp": hp, "max_hp": max_hp})
	hp_lbl.add_theme_font_size_override("font_size", 13)
	hp_row.add_child(hp_lbl)

	# Pod bonus summary
	var bonuses: Dictionary = _sum_pod_bonuses(upgrades)
	var summary_lbl := Label.new()
	summary_lbl.mouse_filter = Control.MOUSE_FILTER_PASS
	summary_lbl.text = _t("interceptors.stats_summary", {
		"gun": int(bonuses["gunnery"]),
		"sys": int(bonuses["systems"]),
		"crash": int(bonuses["crash"]),
		"exh": int(bonuses["exhaustion"]),
	})
	summary_lbl.add_theme_font_size_override("font_size", 12)
	summary_lbl.add_theme_color_override("font_color", Color(0.82, 0.92, 1.0))
	var tm: Node = _get_tooltip_manager()
	if tm != null and tm.has_method("bind_control"):
		tm.call("bind_control", summary_lbl, func() -> Dictionary:
			return {
				"title": _get_fighter_display_name(fighter),
				"summary": summary_lbl.text,
				"details": _t("interceptors.tooltip.stats_details", {
					"pods": upgrades.size(),
					"max_pods": max_pod_slots,
					"gun": int(bonuses["gunnery"]),
					"sys": int(bonuses["systems"]),
					"crash": int(bonuses["crash"]),
					"exh": int(bonuses["exhaustion"]),
				}),
				"accent_color": COLOR_ACCENT_CYAN,
			}
		)
	h_info.add_child(summary_lbl)

	# Right-aligned decommission / clear wreck action button (non-shifting chip style)
	var action_col := VBoxContainer.new()
	action_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	action_col.alignment = BoxContainer.ALIGNMENT_CENTER
	hdr_h.add_child(action_col)

	var is_in_flight: bool = (st in ["intercepting", "engaged", "returning"])
	var is_destroyed: bool = (st == "destroyed")
	var salvage_cr: int = _roster.get_fighter_salvage_value(fighter)
	var is_confirming: bool = (_confirm_decommission_fighter_id == _selected_fighter_id and not is_destroyed)

	_decommission_button = Button.new()
	_decommission_button.custom_minimum_size = Vector2(204, 36)
	if is_destroyed:
		_decommission_button.text = _t("interceptors.button.clear_wreck")
	elif is_confirming:
		_decommission_button.text = _t("interceptors.button.confirm_decommission")
	else:
		_decommission_button.text = _t("interceptors.button.decommission", {"credits": salvage_cr})
	UiButtonStyler.style_chip(_decommission_button, is_confirming, COLOR_ACCENT_RED, 12.0, 6.0)
	_decommission_button.disabled = is_in_flight
	_decommission_button.pressed.connect(_on_decommission_pressed)
	if tm != null and tm.has_method("bind_control"):
		var f_cnt: int = _roster.get_base_fighter_count(_state, _selected_base_id, false)
		var f_cap: int = _roster.get_base_fighter_capacity(_state, _selected_base_id)
		var pods_cnt: int = upgrades.size()
		var dec_title: String = _decommission_button.text
		tm.call("bind_control", _decommission_button, func() -> Dictionary:
			return {
				"title": dec_title,
				"summary": _t("interceptors.tooltip.clear_wreck_summary" if is_destroyed else "interceptors.tooltip.decommission_summary", {"credits": salvage_cr}),
				"details": _t("interceptors.tooltip.decommission_details", {
					"count": f_cnt,
					"cap": f_cap,
					"credits": salvage_cr,
					"pods": pods_cnt,
				}),
				"accent_color": COLOR_ACCENT_RED,
			}
		)
	action_col.add_child(_decommission_button)

	# Transfer fighter button when another hangar base exists
	if _state.bases.size() > 1 and st == "ready":
		var h_targets: Array[Dictionary] = []
		for b: Dictionary in _state.bases:
			var bid: String = str(b.get("id", ""))
			if bid != _selected_base_id and (b.get("facilities", []) as Array).has("pilot_hangar"):
				h_targets.append(b)
		if not h_targets.is_empty():
			var fx_opt := OptionButton.new()
			for i: int in range(h_targets.size()):
				var tb: Dictionary = h_targets[i]
				var tnk2: String = str(tb.get("name_key", ""))
				var tname2: String = _t(tnk2, {"num": int(tb.get("name_num", 1))}) if not tnk2.is_empty() else str(tb.get("name", tb.get("id", "")))
				fx_opt.add_item(tname2, i)
			fx_opt.select(0)
			action_col.add_child(fx_opt)
			var fx_btn := Button.new()
			fx_btn.custom_minimum_size = Vector2(204, 30)
			fx_btn.text = _t("base.button.transfer")
			fx_btn.pressed.connect(func() -> void:
				var idx: int = clampi(fx_opt.selected, 0, h_targets.size() - 1)
				var dest_id: String = str(h_targets[idx]["id"])
				var xr: Dictionary = _roster.start_transfer(_state, "fighter", _selected_fighter_id, dest_id)
				_play_sfx("ui_confirm" if bool(xr.get("ok", false)) else "ui_cancel")
				_show_feedback(xr)
				refresh_all()
			)
			action_col.add_child(fx_btn)
	elif st == "transferring":
		var fx_info: Dictionary = _roster.get_entity_transfer(_state, "fighter", _selected_fighter_id)
		var xl := Label.new()
		xl.text = _t("base.transfer.in_transit_eta", {"hours": "%.0f" % ceilf(float(fx_info.get("hours_remaining", 1.0)))})
		xl.add_theme_font_size_override("font_size", 11)
		xl.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
		action_col.add_child(xl)

	hdr_card.add_child(_wrap_margin(hdr_h, 12, 10))
	_hangar_vbox.add_child(hdr_card)

	# 2. Assigned Pilot Drop Slot + Pilot Progression Card
	var pilot_card := _make_card(COLOR_ACCENT_GOLD)
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 10)
	var phdr := Label.new()
	phdr.text = _t("interceptors.header.pilot_slot")
	phdr.add_theme_font_size_override("font_size", 13)
	phdr.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
	pv.add_child(phdr)

	_pilot_slot = EquipmentDropSlot.new()
	_pilot_slot.configure_slot("pilot", ["pilot"], _t("drag.drop_pilot"), is_editable)
	_pilot_slot.item_dropped.connect(_on_slot_item_dropped)
	_pilot_slot.unequip_requested.connect(_on_slot_unequip)
	_pilot_slot.drag_started.connect(_on_any_drag_started)
	_pilot_slot.drag_ended.connect(_on_any_drag_ended)
	if not pilot.is_empty():
		var p_attrs: Dictionary = pilot.get("attributes", {}) as Dictionary
		var p_sub: String = _t("intercept.pilot_attrs", {
			"gunnery": int(p_attrs.get("gunnery", 5)),
			"evasion": int(p_attrs.get("evasion", 5)),
			"systems": int(p_attrs.get("systems", 5)),
		})
		_pilot_slot.set_equipped(pid, "pilot", str(pilot.get("name", pid)), p_sub, AssetLibrary.get_pilot_portrait(pid), func() -> Dictionary:
			return _build_pilot_tooltip(pilot)
		)
	else:
		_pilot_slot.clear_slot(func() -> Dictionary:
			return {"title": _t("drag.drop_pilot"), "summary": _t("drag.hint_pilot"), "details": "", "accent_color": COLOR_ACCENT_GOLD}
		)
	pv.add_child(_pilot_slot)

	if not pilot.is_empty():
		pv.add_child(_build_pilot_progression_controls(pilot))
		pv.add_child(_build_pilot_skills_card(pilot))

	pilot_card.add_child(_wrap_margin(pv, 12, 10))
	_hangar_vbox.add_child(pilot_card)

	# 3. Fighter Upgrade Pod Drop Slots
	var pods_card := _make_card(COLOR_ACCENT_CYAN)
	var podv := VBoxContainer.new()
	podv.add_theme_constant_override("separation", 8)
	var pod_hdr := Label.new()
	pod_hdr.text = _t("interceptors.header.pods", {"count": upgrades.size(), "max": max_pod_slots})
	pod_hdr.add_theme_font_size_override("font_size", 13)
	pod_hdr.add_theme_color_override("font_color", COLOR_ACCENT_CYAN)
	podv.add_child(pod_hdr)

	var pods_row := HBoxContainer.new()
	pods_row.add_theme_constant_override("separation", 10)
	podv.add_child(pods_row)

	var gd: Node = _get_game_data()
	for idx: int in range(max_pod_slots):
		var slot := EquipmentDropSlot.new()
		slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var s_id: String = "pod_%d" % idx
		slot.configure_slot(s_id, ["fighter_upgrade"], _t("drag.drop_pod"), is_editable)
		slot.item_dropped.connect(_on_slot_item_dropped)
		slot.unequip_requested.connect(_on_slot_unequip)
		slot.drag_started.connect(_on_any_drag_started)
		slot.drag_ended.connect(_on_any_drag_ended)
		if idx < upgrades.size():
			var uid: String = str(upgrades[idx])
			var udef: Dictionary = gd.call("get_manufacturable", uid) as Dictionary if gd != null else {}
			var uname: String = _data_str("manufacturable", uid, "name", str(udef.get("name", uid)))
			var usub: String = _format_pod_stat(udef)
			slot.set_equipped(uid, "fighter_upgrade", uname, usub, AssetLibrary.get_manufacturable_icon(uid, udef), func() -> Dictionary:
				return _build_pod_tooltip(uid, udef)
			)
		else:
			slot.clear_slot(func() -> Dictionary:
				return {"title": _t("drag.drop_pod"), "summary": _t("drag.hint_pod"), "details": "", "accent_color": COLOR_ACCENT_CYAN}
			)
		pods_row.add_child(slot)
		_pod_slots.append(slot)

	pods_card.add_child(_wrap_margin(podv, 12, 10))
	_hangar_vbox.add_child(pods_card)


func _build_pilot_progression_controls(pilot: Dictionary) -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)

	var base: Dictionary = _state.get_base(_selected_base_id)
	var facs: Array = base.get("facilities", []) as Array
	var cur_asgn: String = str(pilot.get("assignment", "duty"))
	var gender: String = str(pilot.get("gender", "m"))
	var xp: int = int(pilot.get("xp", 0))

	var top_r := HBoxContainer.new()
	top_r.add_theme_constant_override("separation", 8)
	var xp_lbl := Label.new()
	xp_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	xp_lbl.text = _t("soldiers.xp_badge", {"xp": xp})
	xp_lbl.add_theme_font_size_override("font_size", 13)
	xp_lbl.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
	top_r.add_child(xp_lbl)

	for aid: String in ["duty", "training_gym"]:
		var abtn := Button.new()
		abtn.custom_minimum_size = Vector2(0, 28)
		abtn.text = _tg("base.assignment." + aid, gender, {}, "unit_assignment")
		var active: bool = (cur_asgn == aid)
		var locked: bool = (aid == "training_gym" and not facs.has("training_gym"))
		abtn.disabled = active or locked or bool(pilot.get("knocked_out_for_run", false))
		abtn.pressed.connect(func() -> void:
			_play_sfx("ui_click")
			_show_feedback(_roster.set_pilot_assignment(_state, pilot, aid))
			refresh_all()
		)
		top_r.add_child(abtn)
	v.add_child(top_r)

	var attrs: Dictionary = pilot.get("attributes", {}) as Dictionary
	for ak: String in RosterManager.PILOT_ATTRS:
		var lvl: int = int(attrs.get(ak, 5))
		var cost: int = RosterManager.get_attribute_upgrade_cost(lvl)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)

		var lbl := Label.new()
		lbl.custom_minimum_size = Vector2(96, 0)
		lbl.text = _t("geoscape.pilot_attr." + ak, {}, "pilot_attr")
		lbl.add_theme_font_size_override("font_size", 12)
		row.add_child(lbl)

		var bar := ProgressBar.new()
		bar.min_value = 0.0
		bar.max_value = float(RosterManager.MAX_ATTR)
		bar.value = float(lvl)
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(0, 12)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.add_theme_stylebox_override("background", _make_box(Color(0.05, 0.10, 0.18), Color(0.22, 0.34, 0.50), 1, 3))
		bar.add_theme_stylebox_override("fill", _make_box(COLOR_ACCENT_GOLD, COLOR_ACCENT_GOLD.lightened(0.2), 0, 3))
		row.add_child(bar)

		var val_lbl := Label.new()
		val_lbl.custom_minimum_size = Vector2(32, 0)
		val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		val_lbl.text = str(lvl)
		val_lbl.add_theme_font_size_override("font_size", 12)
		row.add_child(val_lbl)

		var upg_btn := Button.new()
		upg_btn.custom_minimum_size = Vector2(108, 28)
		upg_btn.text = _t("soldiers.button.upgrade_attr", {"cost": cost})
		upg_btn.disabled = (lvl >= RosterManager.MAX_ATTR or xp < cost)
		upg_btn.pressed.connect(func() -> void:
			_play_sfx("ui_confirm")
			_show_feedback(_roster.upgrade_pilot_attribute(pilot, ak, _state))
			refresh_all()
		)
		row.add_child(upg_btn)
		v.add_child(row)

	return v


func _build_pilot_skills_card(pilot: Dictionary) -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)

	var gd: Node = _get_game_data()
	var eq_active: Array = pilot.get("equipped_skills", []) as Array
	var eq_passive: Array = pilot.get("equipped_passives", []) as Array
	var unlocked: Array = pilot.get("unlocked_skills", []) as Array

	var hdr := Label.new()
	hdr.text = _t("interceptors.header.pilot_skills", {
		"active": eq_active.size(),
		"max_active": RosterManager.MAX_PILOT_EQUIPPED_SKILLS,
		"passive": eq_passive.size(),
		"max_passive": RosterManager.MAX_PILOT_EQUIPPED_PASSIVES,
	})
	hdr.add_theme_font_size_override("font_size", 12)
	hdr.add_theme_color_override("font_color", COLOR_ACCENT_CYAN)
	v.add_child(hdr)

	var all_ps: Array = gd.call("get_all_pilot_skills") as Array if (gd != null and gd.has_method("get_all_pilot_skills")) else []
	for raw_p: Variant in all_ps:
		var psk: Dictionary = raw_p as Dictionary
		var psid: String = str(psk.get("id", ""))
		var ptier: String = str(psk.get("skill_tier", "basic"))
		var is_eq: bool = (eq_active.has(psid) or eq_passive.has(psid))
		var is_unl: bool = unlocked.has(psid)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)

		var it := TextureRect.new()
		it.custom_minimum_size = Vector2(24, 24)
		it.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		it.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		it.texture = AssetLibrary.get_skill_icon(psid)
		row.add_child(it)

		var nm := Label.new()
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nm.text = _data_str("pilot_skill", psid, "name", str(psk.get("name", psid)))
		nm.add_theme_font_size_override("font_size", 11)
		row.add_child(nm)

		var tier_lbl := Label.new()
		tier_lbl.text = _t("skill.tier." + ptier)
		tier_lbl.add_theme_font_size_override("font_size", 10)
		tier_lbl.add_theme_color_override("font_color", COLOR_ACCENT_GOLD if ptier == "consumable" else (COLOR_ACCENT_GREEN if ptier == "passive" else COLOR_ACCENT_CYAN))
		row.add_child(tier_lbl)

		if ptier == "consumable":
			var st_info: Dictionary = _roster.get_equipped_pilot_skill_status(_state, pilot, psid)
			var cur_c: int = int((pilot.get("sortie_charges", {}) as Dictionary).get(psid, 0))
			var ch_lbl := Label.new()
			ch_lbl.text = _t("interceptors.ordnance_charges", {"charges": cur_c, "max": 3, "stock": int(st_info.get("stock", 0))})
			ch_lbl.add_theme_font_size_override("font_size", 10)
			ch_lbl.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
			row.add_child(ch_lbl)

		var btn := Button.new()
		btn.custom_minimum_size = Vector2(96, 24)
		if is_eq:
			btn.text = _t("soldiers.button.unequip")
			btn.pressed.connect(func() -> void:
				_play_sfx("ui_cancel")
				_show_feedback(_roster.unequip_pilot_skill(pilot, psid, _state))
				refresh_all()
			)
		elif is_unl:
			btn.text = _t("soldiers.button.equip")
			btn.disabled = (eq_passive.size() >= RosterManager.MAX_PILOT_EQUIPPED_PASSIVES) if ptier == "passive" else (eq_active.size() >= RosterManager.MAX_PILOT_EQUIPPED_SKILLS)
			btn.pressed.connect(func() -> void:
				_play_sfx("ui_confirm")
				_show_feedback(_roster.equip_pilot_skill(pilot, psid, _state))
				refresh_all()
			)
		else:
			var xp_cost: int = int(psk.get("xp_cost", 90))
			btn.text = _t("soldiers.button.learn", {"cost": xp_cost})
			btn.disabled = (int(pilot.get("xp", 0)) < xp_cost)
			btn.pressed.connect(func() -> void:
				_play_sfx("ui_confirm")
				_show_feedback(_roster.learn_pilot_skill(pilot, psid, _state))
				refresh_all()
			)
		row.add_child(btn)

		var tm: Node = _get_tooltip_manager()
		if tm != null and tm.has_method("bind_control"):
			tm.call("bind_control", row, func() -> Dictionary:
				return {
					"title": _data_str("pilot_skill", psid, "name", str(psk.get("name", psid))),
					"summary": _data_str("pilot_skill", psid, "description", str(psk.get("description", ""))),
					"details": _t("interceptors.tooltip.pilot_skill_details", {
						"bonus": int(psk.get("skill_bonus", 0)),
						"cd": int(psk.get("cooldown", 0)),
						"crash": int(psk.get("crash_bonus", 0)),
					}),
					"accent_color": COLOR_ACCENT_CYAN,
				}
			)
		row.mouse_filter = Control.MOUSE_FILTER_PASS
		v.add_child(row)

	return v


# ------------------------------------------------------------------------------
# Bottom Hangar Tray: Fighter Upgrades & Available Pilots
# ------------------------------------------------------------------------------

func _refresh_inventory_tray() -> void:
	_tray_header.text = _t("interceptors.header.storage")
	_tray_hint.text = _t("drag.tray_hint")

	_clear_children(_tabs_hbox)
	for tid: String in ["upgrades", "pilots"]:
		var tb := Button.new()
		tb.custom_minimum_size = Vector2(0, 26)
		tb.text = _t("interceptors.tray_tab." + tid)
		var active: bool = (_tray_tab == tid)
		UiButtonStyler.style_chip(tb, active, COLOR_ACCENT_CYAN, 12.0, 4.0)
		tb.pressed.connect(func() -> void:
			_play_sfx("ui_click")
			_tray_tab = tid
			_refresh_inventory_tray()
		)
		_tabs_hbox.add_child(tb)

	_clear_children(_tray_items_hbox)
	_inventory_tiles.clear()
	var gd: Node = _get_game_data()

	if _tray_tab == "upgrades":
		var shown: int = 0
		var keys: Array = _state.storage.keys()
		keys.sort()
		for raw_uid: Variant in keys:
			var uid: String = str(raw_uid)
			var qty: int = int(_state.storage.get(uid, 0))
			if qty <= 0:
				continue
			var udef: Dictionary = gd.call("get_manufacturable", uid) as Dictionary if gd != null else {}
			if str(udef.get("category", "")) != "fighter_upgrade":
				continue
			var tile := InventoryItemTile.new()
			var payload: Dictionary = {"kind": "fighter_upgrade", "item_id": uid, "source": "inventory"}
			tile.setup_tile(
				payload,
				_data_str("manufacturable", uid, "name", str(udef.get("name", uid))),
				_format_pod_stat(udef),
				AssetLibrary.get_manufacturable_icon(uid, udef),
				qty,
				COLOR_ACCENT_CYAN,
				func() -> Dictionary: return _build_pod_tooltip(uid, udef),
				true
			)
			tile.drag_started.connect(_on_any_drag_started)
			tile.drag_ended.connect(_on_any_drag_ended)
			tile.quick_equip_requested.connect(_on_quick_equip)
			_tray_items_hbox.add_child(tile)
			_inventory_tiles.append(tile)
			shown += 1
		if shown == 0:
			var el := Label.new()
			el.text = _t("interceptors.upgrades_empty")
			el.add_theme_font_size_override("font_size", 12)
			el.add_theme_color_override("font_color", Color(0.58, 0.72, 0.86))
			_tray_items_hbox.add_child(el)
	else:
		for p: Dictionary in _state.pilots:
			if str(p.get("base_id", "")) != _selected_base_id:
				continue
			var pid: String = str(p.get("id", ""))
			var is_ko: bool = bool(p.get("knocked_out_for_run", false))
			var p_in_tr: bool = bool(p.get("in_transit", false))
			var attrs: Dictionary = p.get("attributes", {}) as Dictionary
			var sub: String = _t("base.status.in_transit") if p_in_tr else (_tg("geoscape.pilot.ko", str(p.get("gender", "m")), {}, "pilot_status") if is_ko else _t("intercept.pilot_attrs", {
				"gunnery": int(attrs.get("gunnery", 5)),
				"evasion": int(attrs.get("evasion", 5)),
				"systems": int(attrs.get("systems", 5)),
			}))
			var tile := InventoryItemTile.new()
			var payload: Dictionary = {"kind": "pilot", "item_id": pid, "source": "inventory"}
			tile.setup_tile(
				payload,
				str(p.get("name", pid)),
				sub,
				AssetLibrary.get_pilot_portrait(pid),
				-1,
				COLOR_ACCENT_RED if is_ko else COLOR_ACCENT_GOLD,
				func() -> Dictionary: return _build_pilot_tooltip(p),
				(not is_ko and not p_in_tr)
			)
			tile.drag_started.connect(_on_any_drag_started)
			tile.drag_ended.connect(_on_any_drag_ended)
			tile.quick_equip_requested.connect(_on_quick_equip)
			var p_wrap := VBoxContainer.new()
			p_wrap.add_theme_constant_override("separation", 3)
			p_wrap.add_child(tile)
			if _state.bases.size() > 1 and not is_ko and not p_in_tr and str(p.get("assigned_fighter_id", "")).is_empty():
				for ob: Dictionary in _state.bases:
					var ob_id: String = str(ob.get("id", ""))
					if ob_id != _selected_base_id and (ob.get("facilities", []) as Array).has("pilot_hangar"):
						var onk: String = str(ob.get("name_key", ""))
						var oname: String = _t(onk, {"num": int(ob.get("name_num", 1))}) if not onk.is_empty() else str(ob.get("name", ob_id))
						var px_btn := Button.new()
						px_btn.custom_minimum_size = Vector2(0, 22)
						px_btn.text = _t("base.button.transfer_to", {"base": oname})
						px_btn.pressed.connect(func() -> void:
							var xr: Dictionary = _roster.start_transfer(_state, "pilot", pid, ob_id)
							_play_sfx("ui_confirm" if bool(xr.get("ok", false)) else "ui_cancel")
							_show_feedback(xr)
							refresh_all()
						)
						p_wrap.add_child(px_btn)
						break
			_tray_items_hbox.add_child(p_wrap)
			_inventory_tiles.append(tile)


# ------------------------------------------------------------------------------
# Drag-and-Drop Handlers
# ------------------------------------------------------------------------------

func _on_any_drag_started(payload: Dictionary) -> void:
	if _pilot_slot != null:
		_pilot_slot.set_drag_highlight(payload)
	for ps: EquipmentDropSlot in _pod_slots:
		ps.set_drag_highlight(payload)


func _on_any_drag_ended() -> void:
	if _pilot_slot != null:
		_pilot_slot.set_drag_highlight({})
	for ps: EquipmentDropSlot in _pod_slots:
		ps.set_drag_highlight({})


func _on_slot_item_dropped(slot_id: String, payload: Dictionary) -> void:
	_on_any_drag_ended()
	var fighter: Dictionary = _state.get_fighter(_selected_fighter_id)
	if fighter.is_empty():
		return
	var item_id: String = str(payload.get("item_id", ""))
	if slot_id == "pilot":
		_show_feedback(_roster.assign_pilot_to_fighter(_state, fighter, item_id))
	elif slot_id.begins_with("pod_"):
		_show_feedback(_roster.install_fighter_upgrade(_state, fighter, item_id))
	refresh_all()


func _on_slot_unequip(slot_id: String) -> void:
	var fighter: Dictionary = _state.get_fighter(_selected_fighter_id)
	if fighter.is_empty():
		return
	if slot_id == "pilot":
		_show_feedback(_roster.assign_pilot_to_fighter(_state, fighter, ""))
	elif slot_id.begins_with("pod_"):
		var idx: int = int(slot_id.replace("pod_", ""))
		var upgrades: Array = fighter.get("upgrades", []) as Array
		if idx >= 0 and idx < upgrades.size():
			_show_feedback(_roster.remove_fighter_upgrade(_state, fighter, str(upgrades[idx])))
	refresh_all()


func _on_tray_unequip(slot_id: String, _payload: Dictionary) -> void:
	_on_slot_unequip(slot_id)


func _on_quick_equip(payload: Dictionary) -> void:
	var kind: String = str(payload.get("kind", ""))
	if kind == "pilot":
		_on_slot_item_dropped("pilot", payload)
	elif kind == "fighter_upgrade":
		_on_slot_item_dropped("pod_0", payload)


# ------------------------------------------------------------------------------
# Tooltips & Helpers
# ------------------------------------------------------------------------------

func _build_pod_tooltip(uid: String, udef: Dictionary) -> Dictionary:
	return {
		"title": _data_str("manufacturable", uid, "name", str(udef.get("name", uid))),
		"summary": _format_pod_stat(udef),
		"details": _data_str("manufacturable", uid, "description", str(udef.get("description", ""))),
		"accent_color": COLOR_ACCENT_CYAN,
	}


func _build_pilot_tooltip(pilot: Dictionary) -> Dictionary:
	var attrs: Dictionary = pilot.get("attributes", {}) as Dictionary
	var is_ko: bool = bool(pilot.get("knocked_out_for_run", false))
	var g: String = str(pilot.get("gender", "m"))
	var details_str: String = _t("intercept.pilot_attrs", {
		"gunnery": int(attrs.get("gunnery", 5)),
		"evasion": int(attrs.get("evasion", 5)),
		"systems": int(attrs.get("systems", 5)),
	}) + "\n" + _t("soldiers.xp_badge", {"xp": int(pilot.get("xp", 0))})
	var assigned_fid: String = str(pilot.get("assigned_fighter_id", ""))
	if not assigned_fid.is_empty():
		var assigned_f: Dictionary = _state.get_fighter(assigned_fid)
		if not assigned_f.is_empty():
			details_str += "\n" + _t("interceptors.tooltip.pilot_assigned", {"fighter": _get_fighter_display_name(assigned_f)})
	return {
		"title": str(pilot.get("name", "")),
		"summary": _tg("geoscape.pilot.ko" if is_ko else "geoscape.pilot.ready", g, {}, "pilot_status"),
		"details": details_str,
		"accent_color": COLOR_ACCENT_RED if is_ko else COLOR_ACCENT_GOLD,
	}


func _format_pod_stat(item: Dictionary) -> String:
	var stats: Dictionary = item.get("stats", {}) as Dictionary
	var parts: Array[String] = []
	var gun: int = int(stats.get("interception_gunnery_bonus", 0))
	if gun > 0:
		parts.append(_t("base.gear_stat.gunnery", {"val": gun}))
	var sys_b: int = int(stats.get("interception_systems_bonus", 0))
	if sys_b > 0:
		parts.append(_t("base.gear_stat.systems", {"val": sys_b}))
	var crash_b: int = int(stats.get("interception_crash_bonus", 0))
	if crash_b > 0:
		parts.append(_t("base.gear_stat.crash", {"val": crash_b}))
	var exh_b: int = int(stats.get("interception_exhaustion_bonus", 0))
	if exh_b > 0:
		parts.append(_t("base.gear_stat.exhaustion", {"val": exh_b}))
	return " · ".join(parts)


func _sum_pod_bonuses(upgrades: Array) -> Dictionary:
	var out: Dictionary = {"gunnery": 0, "systems": 0, "crash": 0, "exhaustion": 0}
	var gd: Node = _get_game_data()
	if gd == null:
		return out
	for raw_uid: Variant in upgrades:
		var udef: Dictionary = gd.call("get_manufacturable", str(raw_uid)) as Dictionary
		var st: Dictionary = udef.get("stats", {}) as Dictionary
		out["gunnery"] = int(out["gunnery"]) + int(st.get("interception_gunnery_bonus", 0))
		out["systems"] = int(out["systems"]) + int(st.get("interception_systems_bonus", 0))
		out["crash"] = int(out["crash"]) + int(st.get("interception_crash_bonus", 0))
		out["exhaustion"] = int(out["exhaustion"]) + int(st.get("interception_exhaustion_bonus", 0))
	return out


func _get_fighter_display_name(f: Dictionary) -> String:
	var nk: String = str(f.get("name_key", ""))
	if not nk.is_empty():
		return _t(nk)
	return str(f.get("name", f.get("id", "")))


func _make_card(border_col: Color) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _make_box(COLOR_CARD_BG, Color(border_col.r, border_col.g, border_col.b, 0.55), 2, 8))
	return p


func _wrap_margin(child: Control, px: int = 10, py: int = 8) -> MarginContainer:
	var m := MarginContainer.new()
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
