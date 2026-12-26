# res://scripts/base/soldiers_screen.gd
# Dedicated Soldiers Management Screen (UX Phase 2) with tactile drag-and-drop
# Weapon & Armor slots, XP attribute upgrades, skill loadout manager, and shared storage tray.
class_name SoldiersScreen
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

const ROLE_COLORS: Dictionary = {
	"assault": Color(0.902, 0.224, 0.275),
	"sniper": Color(0.227, 0.525, 1.000),
	"tech": Color(0.000, 0.831, 1.000),
	"envoy": Color(0.608, 0.365, 0.898),
}

const FILTER_IDS: Array[String] = ["all", "weapon", "armor", "consumable"]
const ROLE_IDS: Array[String] = ["assault", "sniper", "tech", "envoy"]
const SKILL_TIER_FILTERS: Array[String] = ["all", "consumable", "advanced", "basic", "passive"]
const TIER_ORDER: Dictionary = {"consumable": 0, "advanced": 1, "basic": 2, "passive": 3}

const COLOR_TIER_CONSUMABLE := Color(1.000, 0.720, 0.250)
const COLOR_TIER_ADVANCED := Color(0.000, 0.831, 1.000)
const COLOR_TIER_BASIC := Color(0.620, 0.740, 0.880)
const COLOR_TIER_PASSIVE := Color(0.320, 0.880, 0.620)

var _state: RunState
var _base_ops: BaseOpsManager
var _roster: RosterManager
var _selected_base_id: String = "base_hq"
var _selected_soldier_id: String = ""
var _inventory_filter: String = "all"
var _skill_tier_filter: String = "all"
var _recruit_role_idx: int = 0
var _ui_initialized: bool = false

var _nav_bar: ManagementNavBar
var _status_label: Label
var _dossier_vbox: VBoxContainer
var _roster_header: Label
var _roster_list: VBoxContainer
var _recruit_role_option: OptionButton
var _recruit_button: Button
var _inventory_tray: InventoryDropTray
var _tray_header: Label
var _filter_hbox: HBoxContainer
var _tray_hint: Label
var _tray_items_hbox: HBoxContainer

var _weapon_slot: EquipmentDropSlot
var _armor_slot: EquipmentDropSlot
var _attr_upgrade_buttons: Dictionary = {} # attr_key -> Button
var _roster_buttons: Array[Button] = []
var _inventory_tiles: Array[InventoryItemTile] = []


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
	_dossier_vbox = root_vbox.get_node("MiddleHBox/DossierPanel/DossierMargin/DossierScroll/DossierVBox") as VBoxContainer
	_roster_header = root_vbox.get_node("MiddleHBox/RosterPanel/RosterMargin/RosterVBox/RosterHeader") as Label
	_roster_list = root_vbox.get_node("MiddleHBox/RosterPanel/RosterMargin/RosterVBox/RosterScroll/RosterList") as VBoxContainer
	_recruit_role_option = root_vbox.get_node("MiddleHBox/RosterPanel/RosterMargin/RosterVBox/RecruitBox/RecruitRoleOption") as OptionButton
	_recruit_button = root_vbox.get_node("MiddleHBox/RosterPanel/RosterMargin/RosterVBox/RecruitBox/RecruitButton") as Button
	_inventory_tray = root_vbox.get_node("InventoryTray") as InventoryDropTray
	_tray_header = root_vbox.get_node("InventoryTray/TrayMargin/TrayVBox/TrayHeaderHBox/TrayHeader") as Label
	_filter_hbox = root_vbox.get_node("InventoryTray/TrayMargin/TrayVBox/TrayHeaderHBox/FilterHBox") as HBoxContainer
	_tray_hint = root_vbox.get_node("InventoryTray/TrayMargin/TrayVBox/TrayHeaderHBox/TrayHint") as Label
	_tray_items_hbox = root_vbox.get_node("InventoryTray/TrayMargin/TrayVBox/TrayScroll/TrayItemsHBox") as HBoxContainer

	_nav_bar.navigate_requested.connect(func(sid: String) -> void: navigate_requested.emit(sid, _selected_base_id))
	_nav_bar.base_changed.connect(func(bid: String) -> void:
		_selected_base_id = bid
		_ensure_valid_soldier()
		refresh_all()
	)
	_nav_bar.help_requested.connect(func() -> void: help_requested.emit())
	_nav_bar.options_requested.connect(func() -> void: options_requested.emit())

	_recruit_role_option.item_selected.connect(func(idx: int) -> void: _recruit_role_idx = idx)
	_recruit_button.pressed.connect(_on_recruit_pressed)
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
	_status_label.visible = false
	_ensure_valid_soldier()
	refresh_all()


func get_selected_soldier_id() -> String:
	return _selected_soldier_id


func get_weapon_slot() -> EquipmentDropSlot:
	return _weapon_slot


func get_armor_slot() -> EquipmentDropSlot:
	return _armor_slot


func get_inventory_drop_tray() -> InventoryDropTray:
	return _inventory_tray


func get_attribute_upgrade_button(attr_key: String) -> Button:
	return _attr_upgrade_buttons.get(attr_key, null) as Button


func get_roster_buttons() -> Array[Button]:
	return _roster_buttons.duplicate()


func get_inventory_tiles() -> Array[InventoryItemTile]:
	return _inventory_tiles.duplicate()


func get_tutorial_spotlight(target_id: String) -> Control:
	_ensure_ui_initialized()
	match target_id:
		"tabs":
			return _nav_bar
		"dossier_panel":
			return $OuterMargin/RootVBox/MiddleHBox/DossierPanel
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
	_ensure_valid_soldier()

	_nav_bar.setup(_state, "soldiers", _selected_base_id)
	_refresh_roster_list()
	_refresh_dossier()
	_refresh_inventory_tray()


func _ensure_valid_soldier() -> void:
	if _state == null:
		_selected_soldier_id = ""
		return
	if not _selected_soldier_id.is_empty():
		var cur: Dictionary = _state.get_soldier(_selected_soldier_id)
		if not cur.is_empty() and str(cur.get("base_id", "")) == _selected_base_id:
			return
	for s: Dictionary in _state.soldiers:
		if str(s.get("base_id", "")) == _selected_base_id:
			_selected_soldier_id = str(s.get("id", ""))
			return
	_selected_soldier_id = str(_state.soldiers[0].get("id", "")) if not _state.soldiers.is_empty() else ""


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
# Right Column: Roster List & Recruitment
# ------------------------------------------------------------------------------

func _refresh_roster_list() -> void:
	var cap: int = _roster.get_base_soldier_capacity(_state, _selected_base_id)
	var stationed: Array[Dictionary] = []
	for s: Dictionary in _state.soldiers:
		if str(s.get("base_id", "")) == _selected_base_id:
			stationed.append(s)
	_roster_header.text = _t("soldiers.header.roster", {"count": stationed.size(), "cap": cap})

	_clear_children(_roster_list)
	_roster_buttons.clear()

	for s: Dictionary in stationed:
		var sid: String = str(s.get("id", ""))
		var is_sel: bool = (sid == _selected_soldier_id)
		var hp: int = int(s.get("hp", 0))
		var max_hp: int = maxi(1, int(s.get("max_hp", 10)))
		var is_ko: bool = bool(s.get("knocked_out_for_run", false)) or hp <= 0
		var role_id: String = str(s.get("role", "assault"))
		var role_col: Color = ROLE_COLORS.get(role_id, COLOR_ACCENT_CYAN)
		var can_upg: bool = _can_soldier_afford_any_upgrade(s)

		var btn := Button.new()
		btn.custom_minimum_size = Vector2(0, 72)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var bg: Color = COLOR_CARD_SELECTED if is_sel else COLOR_CARD_BG
		var bd: Color = COLOR_ACCENT_GOLD if is_sel else (COLOR_ACCENT_RED if is_ko else role_col.lerp(COLOR_ACCENT_CYAN, 0.25))
		UiButtonStyler.style_card_button(btn, bg, bd, is_sel, 8)
		btn.pressed.connect(func() -> void:
			_play_sfx("ui_click")
			_selected_soldier_id = sid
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

		var ptex: Texture2D = AssetLibrary.get_role_portrait(role_id)
		if ptex != null:
			var pt := TextureRect.new()
			pt.mouse_filter = Control.MOUSE_FILTER_IGNORE
			pt.custom_minimum_size = Vector2(48, 48)
			pt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			pt.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			pt.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			pt.texture = ptex
			if is_ko:
				pt.modulate = Color(0.45, 0.45, 0.52, 0.65)
			h.add_child(pt)

		var v := VBoxContainer.new()
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		v.add_theme_constant_override("separation", 2)
		h.add_child(v)

		var top_r := HBoxContainer.new()
		top_r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(top_r)

		var nl := Label.new()
		nl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nl.text = str(s.get("name", sid))
		nl.add_theme_font_size_override("font_size", 14)
		nl.add_theme_color_override("font_color", Color.WHITE if not is_ko else Color(0.75, 0.55, 0.55))
		top_r.add_child(nl)

		if can_upg and not is_ko:
			var xp_b := Label.new()
			xp_b.mouse_filter = Control.MOUSE_FILTER_IGNORE
			xp_b.text = _t("soldiers.badge.xp_ready")
			xp_b.add_theme_font_size_override("font_size", 10)
			xp_b.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
			top_r.add_child(xp_b)

		var sub_l := Label.new()
		sub_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var asgn: String = str(s.get("assignment", "duty"))
		var in_tr: bool = bool(s.get("in_transit", false))
		var status_txt: String = _t("base.status.in_transit") if in_tr else (_t("squad.status.ko") if is_ko else _tg("base.assignment." + asgn, str(s.get("gender", "m")), {}, "unit_assignment"))
		sub_l.text = _t("soldiers.roster_line", {
			"role": _get_soldier_role_label(s),
			"hp": hp,
			"max_hp": max_hp,
			"status": status_txt,
		})
		sub_l.add_theme_font_size_override("font_size", 10)
		sub_l.add_theme_color_override("font_color", COLOR_ACCENT_RED if is_ko else Color(0.78, 0.88, 0.98))
		v.add_child(sub_l)

		var hp_bar := ProgressBar.new()
		hp_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hp_bar.min_value = 0.0
		hp_bar.max_value = float(max_hp)
		hp_bar.value = float(hp)
		hp_bar.show_percentage = false
		hp_bar.custom_minimum_size = Vector2(0, 6)
		var fcol: Color = COLOR_ACCENT_GREEN if hp > max_hp * 0.65 else (COLOR_ACCENT_GOLD if hp > max_hp * 0.35 else COLOR_ACCENT_RED)
		hp_bar.add_theme_stylebox_override("background", _make_box(Color(0.05, 0.10, 0.18), Color(0.20, 0.32, 0.48), 1, 2))
		hp_bar.add_theme_stylebox_override("fill", _make_box(fcol, fcol, 0, 2))
		v.add_child(hp_bar)

		_roster_list.add_child(btn)
		_roster_buttons.append(btn)

	_recruit_role_option.clear()
	for i: int in range(ROLE_IDS.size()):
		var rid: String = ROLE_IDS[i]
		_recruit_role_option.add_item(_data_str("role", rid, "name", rid.capitalize()), i)
	_recruit_role_option.select(clampi(_recruit_role_idx, 0, ROLE_IDS.size() - 1))

	_recruit_button.text = _t("soldiers.button.recruit", {
		"cost": RunState.RECRUIT_SOLDIER_COST,
		"count": stationed.size(),
		"cap": cap,
	})
	_recruit_button.disabled = (stationed.size() >= cap or _state.credits < RunState.RECRUIT_SOLDIER_COST)


func _on_recruit_pressed() -> void:
	var rid: String = ROLE_IDS[clampi(_recruit_role_idx, 0, ROLE_IDS.size() - 1)]
	var res: Dictionary = _roster.recruit_soldier(_state, _selected_base_id, rid)
	if bool(res.get("ok", false)):
		_play_sfx("ui_confirm")
		var new_s: Dictionary = res.get("soldier", {}) as Dictionary
		_selected_soldier_id = str(new_s.get("id", _selected_soldier_id))
	else:
		_play_sfx("ui_cancel")
	_show_feedback(res)
	refresh_all()


# ------------------------------------------------------------------------------
# Main Area: Selected Soldier Dossier, Attributes, Equipment Drop Slots & Skills
# ------------------------------------------------------------------------------

func _refresh_dossier() -> void:
	_clear_children(_dossier_vbox)
	_attr_upgrade_buttons.clear()
	_weapon_slot = null
	_armor_slot = null

	var soldier: Dictionary = _state.get_soldier(_selected_soldier_id)
	if soldier.is_empty():
		return

	var hp: int = int(soldier.get("hp", 0))
	var max_hp: int = maxi(1, int(soldier.get("max_hp", 10)))
	var is_ko: bool = bool(soldier.get("knocked_out_for_run", false)) or hp <= 0
	var role_id: String = str(soldier.get("role", "assault"))
	var role_col: Color = ROLE_COLORS.get(role_id, COLOR_ACCENT_CYAN)
	var gender: String = str(soldier.get("gender", "m"))
	var base: Dictionary = _state.get_base(_selected_base_id)
	var facs: Array = base.get("facilities", []) as Array

	# 1. Header Card
	var hdr_card := _make_card(role_col)
	var hdr_h := HBoxContainer.new()
	hdr_h.add_theme_constant_override("separation", 16)
	var ptex: Texture2D = AssetLibrary.get_role_portrait(role_id)
	if ptex != null:
		var pt := TextureRect.new()
		pt.custom_minimum_size = Vector2(112, 112)
		pt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		pt.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pt.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pt.texture = ptex
		if is_ko:
			pt.modulate = Color(0.45, 0.45, 0.52, 0.65)
		hdr_h.add_child(pt)

	var h_info := VBoxContainer.new()
	h_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h_info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h_info.add_theme_constant_override("separation", 6)
	hdr_h.add_child(h_info)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 12)
	h_info.add_child(title_row)

	var name_lbl := Label.new()
	name_lbl.text = str(soldier.get("name", ""))
	name_lbl.add_theme_font_size_override("font_size", 24)
	name_lbl.add_theme_color_override("font_color", Color.WHITE)
	title_row.add_child(name_lbl)

	var role_badge := Label.new()
	role_badge.text = _t("squad.status.ko") if is_ko else _get_soldier_role_label(soldier)
	role_badge.add_theme_font_size_override("font_size", 14)
	role_badge.add_theme_color_override("font_color", COLOR_ACCENT_RED if is_ko else role_col.lightened(0.3))
	title_row.add_child(role_badge)

	var xp_pill := Label.new()
	xp_pill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	xp_pill.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	xp_pill.text = _t("soldiers.xp_badge", {"xp": int(soldier.get("xp", 0))})
	xp_pill.add_theme_font_size_override("font_size", 16)
	xp_pill.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
	title_row.add_child(xp_pill)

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
	var hp_col: Color = COLOR_ACCENT_GREEN if hp > max_hp * 0.65 else (COLOR_ACCENT_GOLD if hp > max_hp * 0.35 else COLOR_ACCENT_RED)
	hp_bar.add_theme_stylebox_override("background", _make_box(Color(0.05, 0.10, 0.18), Color(0.24, 0.36, 0.52), 1, 4))
	hp_bar.add_theme_stylebox_override("fill", _make_box(hp_col, hp_col.lightened(0.2), 0, 4))
	hp_row.add_child(hp_bar)
	var hp_lbl := Label.new()
	hp_lbl.text = _t("squad.hp.ko", {"max_hp": max_hp}) if is_ko else _t("squad.hp.active", {"hp": hp, "max_hp": max_hp})
	hp_lbl.add_theme_font_size_override("font_size", 13)
	hp_row.add_child(hp_lbl)

	# Assignment buttons
	var asgn_row := HBoxContainer.new()
	asgn_row.add_theme_constant_override("separation", 6)
	h_info.add_child(asgn_row)
	var cur_asgn: String = str(soldier.get("assignment", "duty"))
	for aid: String in ["duty", "medbay", "training_gym"]:
		var abtn := Button.new()
		abtn.custom_minimum_size = Vector2(0, 30)
		abtn.text = _tg("base.assignment." + aid, gender, {}, "unit_assignment")
		var active: bool = (cur_asgn == aid)
		var locked: bool = (aid == "medbay" and not (facs.has("medbay") or facs.has("advanced_medbay"))) or (aid == "training_gym" and not facs.has("training_gym"))
		abtn.disabled = locked or is_ko or active
		if active:
			UiButtonStyler.style_button_with_disabled(
				abtn,
				Color(0.10, 0.32, 0.44), COLOR_ACCENT_CYAN,
				Color(0.14, 0.38, 0.52), COLOR_ACCENT_CYAN,
				Color(0.08, 0.28, 0.40), COLOR_ACCENT_GOLD,
				Color(0.10, 0.32, 0.44), COLOR_ACCENT_CYAN,
				2, 6, 14.0, 6.0
			)
		abtn.pressed.connect(func() -> void:
			_play_sfx("ui_click")
			_show_feedback(_roster.set_soldier_assignment(_state, soldier, aid))
			refresh_all()
		)
		var tm: Node = _get_tooltip_manager()
		if tm != null and tm.has_method("bind_control"):
			tm.call("bind_control", abtn, func() -> Dictionary:
				return {
					"title": _tg("base.assignment." + aid, gender, {}, "unit_assignment"),
					"summary": _t("soldiers.tooltip.assignment_locked") if locked else _t("soldiers.tooltip.assignment." + aid),
					"details": _t("soldiers.tooltip.assignment_details." + aid),
					"accent_color": COLOR_ACCENT_CYAN,
				}
			)
		asgn_row.add_child(abtn)

	# Multi-base transfer controls
	if _state.bases.size() > 1:
		var xfer_info: Dictionary = _roster.get_entity_transfer(_state, "soldier", _selected_soldier_id)
		var xfer_row := HBoxContainer.new()
		xfer_row.add_theme_constant_override("separation", 6)
		if not xfer_info.is_empty():
			var x_lbl := Label.new()
			x_lbl.text = _t("base.transfer.in_transit_eta", {"hours": "%.0f" % ceilf(float(xfer_info.get("hours_remaining", 1.0)))})
			x_lbl.add_theme_font_size_override("font_size", 12)
			x_lbl.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
			xfer_row.add_child(x_lbl)
			h_info.add_child(xfer_row)
		elif not is_ko:
			var other_bases: Array[Dictionary] = []
			for b: Dictionary in _state.bases:
				if str(b.get("id", "")) != _selected_base_id:
					other_bases.append(b)
			if not other_bases.is_empty():
				var x_opt := OptionButton.new()
				for i: int in range(other_bases.size()):
					var ob: Dictionary = other_bases[i]
					var onk: String = str(ob.get("name_key", ""))
					var oname: String = _t(onk, {"num": int(ob.get("name_num", 1))}) if not onk.is_empty() else str(ob.get("name", ob.get("id", "")))
					var hrs: float = _roster.get_transfer_hours(_state, _selected_base_id, str(ob["id"]))
					x_opt.add_item("%s (%.0fh)" % [oname, hrs], i)
				x_opt.select(0)
				xfer_row.add_child(x_opt)
				var x_btn := Button.new()
				x_btn.custom_minimum_size = Vector2(0, 28)
				x_btn.text = _t("base.button.transfer")
				x_btn.pressed.connect(func() -> void:
					var idx: int = clampi(x_opt.selected, 0, other_bases.size() - 1)
					var dest_id: String = str(other_bases[idx]["id"])
					var xr: Dictionary = _roster.start_transfer(_state, "soldier", _selected_soldier_id, dest_id)
					_play_sfx("ui_confirm" if bool(xr.get("ok", false)) else "ui_cancel")
					_show_feedback(xr)
					refresh_all()
				)
				xfer_row.add_child(x_btn)
				h_info.add_child(xfer_row)

	hdr_card.add_child(_wrap_margin(hdr_h, 12, 10))
	_dossier_vbox.add_child(hdr_card)

	# 2. Body Split: Left (Attributes + Equipment Drop Slots + Consumables) | Right (Equipped Skills + Skill Library)
	var body_hbox := HBoxContainer.new()
	body_hbox.add_theme_constant_override("separation", 12)
	_dossier_vbox.add_child(body_hbox)

	var left_col := VBoxContainer.new()
	left_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_col.size_flags_stretch_ratio = 1.0
	left_col.add_theme_constant_override("separation", 10)
	body_hbox.add_child(left_col)

	var right_col := VBoxContainer.new()
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_col.size_flags_stretch_ratio = 1.15
	right_col.add_theme_constant_override("separation", 10)
	body_hbox.add_child(right_col)

	left_col.add_child(_build_attributes_card(soldier))
	left_col.add_child(_build_equipment_card(soldier))
	left_col.add_child(_build_consumables_strip(soldier))

	right_col.add_child(_build_equipped_skills_card(soldier))
	right_col.add_child(_build_equipped_passives_card(soldier))
	right_col.add_child(_build_skill_library_card(soldier))


func _build_attributes_card(soldier: Dictionary) -> Control:
	var card := _make_card(COLOR_ACCENT_CYAN)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)

	var hdr := Label.new()
	hdr.text = _t("soldiers.header.attributes")
	hdr.add_theme_font_size_override("font_size", 13)
	hdr.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
	v.add_child(hdr)

	var attrs: Dictionary = soldier.get("attributes", {}) as Dictionary
	var xp: int = int(soldier.get("xp", 0))
	for ak: String in RosterManager.SOLDIER_ATTRS:
		var lvl: int = int(attrs.get(ak, 1))
		var cost: int = RosterManager.get_attribute_upgrade_cost(lvl)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)

		var lbl := Label.new()
		lbl.custom_minimum_size = Vector2(92, 0)
		var attr_key: String = "term.tech" if ak == "tech" else "term.attr." + ak
		lbl.text = _t(attr_key, {}, "attribute")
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
		bar.add_theme_stylebox_override("fill", _make_box(COLOR_ACCENT_CYAN, COLOR_ACCENT_CYAN.lightened(0.25), 0, 3))
		row.add_child(bar)

		var val_lbl := Label.new()
		val_lbl.custom_minimum_size = Vector2(36, 0)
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
			_show_feedback(_roster.upgrade_soldier_attribute(soldier, ak, _state))
			refresh_all()
		)
		var tm: Node = _get_tooltip_manager()
		if tm != null and tm.has_method("bind_control"):
			tm.call("bind_control", upg_btn, func() -> Dictionary:
				var extra: String = _t("soldiers.tooltip.brawn_hp") if ak == "brawn" else _t("soldiers.tooltip.attr_effect")
				return {
					"title": _t(attr_key, {}, "attribute"),
					"summary": _t("soldiers.tooltip.attr_summary", {"level": lvl, "next": mini(RosterManager.MAX_ATTR, lvl + 1), "cost": cost}),
					"details": _t("soldiers.tooltip.attr_details", {"level": lvl, "cost": cost, "extra": extra}),
					"accent_color": COLOR_ACCENT_GOLD,
				}
			)
		_attr_upgrade_buttons[ak] = upg_btn
		row.add_child(upg_btn)
		v.add_child(row)

	card.add_child(_wrap_margin(v, 10, 8))
	return card


func _build_equipment_card(soldier: Dictionary) -> Control:
	var card := _make_card(COLOR_ACCENT_GOLD)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)

	var hdr := Label.new()
	hdr.text = _t("soldiers.header.equipment")
	hdr.add_theme_font_size_override("font_size", 13)
	hdr.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
	v.add_child(hdr)

	var slots_row := HBoxContainer.new()
	slots_row.add_theme_constant_override("separation", 10)
	v.add_child(slots_row)

	var gd: Node = _get_game_data()

	_weapon_slot = EquipmentDropSlot.new()
	_weapon_slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_weapon_slot.configure_slot("weapon", ["weapon"], _t("drag.drop_weapon"))
	_weapon_slot.item_dropped.connect(_on_slot_item_dropped)
	_weapon_slot.unequip_requested.connect(_on_slot_unequip)
	_weapon_slot.drag_started.connect(_on_any_drag_started)
	_weapon_slot.drag_ended.connect(_on_any_drag_ended)
	var wid: String = str(soldier.get("weapon_id", ""))
	if not wid.is_empty():
		var wdef: Dictionary = gd.call("get_manufacturable", wid) as Dictionary if gd != null else {}
		var wname: String = _data_str("manufacturable", wid, "name", str(wdef.get("name", wid)))
		var wsub: String = _format_compact_gear_stat(wdef)
		_weapon_slot.set_equipped(wid, "weapon", wname, wsub, AssetLibrary.get_manufacturable_icon(wid, wdef), func() -> Dictionary:
			return _build_item_tooltip(wid, wdef, soldier)
		)
	else:
		_weapon_slot.clear_slot(func() -> Dictionary:
			return {"title": _t("drag.drop_weapon"), "summary": _t("drag.hint_weapon"), "details": "", "accent_color": COLOR_ACCENT_CYAN}
		)
	slots_row.add_child(_weapon_slot)

	_armor_slot = EquipmentDropSlot.new()
	_armor_slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_armor_slot.configure_slot("armor", ["armor"], _t("drag.drop_armor"))
	_armor_slot.item_dropped.connect(_on_slot_item_dropped)
	_armor_slot.unequip_requested.connect(_on_slot_unequip)
	_armor_slot.drag_started.connect(_on_any_drag_started)
	_armor_slot.drag_ended.connect(_on_any_drag_ended)
	var aid: String = str(soldier.get("armor_id", ""))
	if not aid.is_empty():
		var adef: Dictionary = gd.call("get_manufacturable", aid) as Dictionary if gd != null else {}
		var aname: String = _data_str("manufacturable", aid, "name", str(adef.get("name", aid)))
		var asub: String = _format_compact_gear_stat(adef)
		_armor_slot.set_equipped(aid, "armor", aname, asub, AssetLibrary.get_manufacturable_icon(aid, adef), func() -> Dictionary:
			return _build_item_tooltip(aid, adef, soldier)
		)
	else:
		_armor_slot.clear_slot(func() -> Dictionary:
			return {"title": _t("drag.drop_armor"), "summary": _t("drag.hint_armor"), "details": "", "accent_color": COLOR_ACCENT_CYAN}
		)
	slots_row.add_child(_armor_slot)

	card.add_child(_wrap_margin(v, 10, 8))
	return card


func _build_consumables_strip(soldier: Dictionary) -> Control:
	var card := _make_card(Color(0.28, 0.56, 0.78))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	var hdr := Label.new()
	hdr.text = _t("soldiers.header.consumables")
	hdr.add_theme_font_size_override("font_size", 12)
	hdr.add_theme_color_override("font_color", COLOR_ACCENT_CYAN)
	v.add_child(hdr)

	var gd: Node = _get_game_data()
	var found: bool = false
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	for raw_sid: Variant in soldier.get("equipped_skills", []):
		var sid: String = str(raw_sid)
		var sk: Dictionary = gd.call("get_skill", sid) as Dictionary if gd != null else {}
		var cons_var: Variant = sk.get("consumable", null)
		if cons_var == null or typeof(cons_var) != TYPE_DICTIONARY:
			continue
		found = true
		var cons: Dictionary = cons_var as Dictionary
		var cid: String = str(cons.get("consumable_id", ""))
		var max_c: int = int(cons.get("max_charges_per_mission", 3))
		var cur_c: int = int((soldier.get("mission_charges", {}) as Dictionary).get(sid, 0))
		var stock: int = int(_state.storage.get(cid, 0))
		var lbl := Label.new()
		lbl.text = _t("soldiers.consumable_status", {
			"skill": _data_str("skill", sid, "name", sid),
			"charges": cur_c,
			"max": max_c,
			"stock": stock,
		})
		lbl.add_theme_font_size_override("font_size", 11)
		lbl.add_theme_color_override("font_color", COLOR_ACCENT_RED if (cur_c == 0 and stock == 0) else Color(0.84, 0.94, 1.0))
		h.add_child(lbl)

	if not found:
		var none_lbl := Label.new()
		none_lbl.text = _t("soldiers.consumables_none")
		none_lbl.add_theme_font_size_override("font_size", 11)
		none_lbl.add_theme_color_override("font_color", Color(0.62, 0.74, 0.88))
		v.add_child(none_lbl)
	else:
		v.add_child(h)

	card.add_child(_wrap_margin(v, 10, 8))
	return card


func _build_equipped_skills_card(soldier: Dictionary) -> Control:
	var card := _make_card(COLOR_ACCENT_CYAN)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)

	var equipped: Array = soldier.get("equipped_skills", []) as Array
	var hdr := Label.new()
	hdr.text = _t("soldiers.header.equipped_skills", {"count": equipped.size(), "max": RosterManager.MAX_EQUIPPED_SKILLS})
	hdr.add_theme_font_size_override("font_size", 13)
	hdr.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
	v.add_child(hdr)

	var gd: Node = _get_game_data()
	var sorted_eq: Array = equipped.duplicate()
	sorted_eq.sort_custom(func(a: Variant, b: Variant) -> bool:
		var sa: Dictionary = gd.call("get_skill", str(a)) as Dictionary if gd != null else {}
		var sb: Dictionary = gd.call("get_skill", str(b)) as Dictionary if gd != null else {}
		var oa: int = int(TIER_ORDER.get(str(sa.get("skill_tier", "basic")), 2))
		var ob: int = int(TIER_ORDER.get(str(sb.get("skill_tier", "basic")), 2))
		if oa != ob:
			return oa < ob
		return str(a) < str(b)
	)
	var soldier_role: String = str(soldier.get("role", "assault"))
	for raw_sid: Variant in sorted_eq:
		var sid: String = str(raw_sid)
		var sk: Dictionary = gd.call("get_skill", sid) as Dictionary if gd != null else {}
		var sk_tier: String = str(sk.get("skill_tier", "basic"))
		var role_aff: String = str(sk.get("role_affinity", soldier_role))
		var aff_col: Color = AssetLibrary.get_role_color(role_aff)
		var card_row := _make_skill_accent_row(aff_col)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)

		var icon_tex: Texture2D = AssetLibrary.get_skill_icon(sid)
		if icon_tex != null:
			var it := TextureRect.new()
			it.custom_minimum_size = Vector2(28, 28)
			it.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			it.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			it.texture = icon_tex
			row.add_child(it)

		var nm := Label.new()
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nm.text = _data_str("skill", sid, "name", str(sk.get("name", sid)))
		nm.add_theme_font_size_override("font_size", 12)
		row.add_child(nm)

		var tier_lbl := Label.new()
		tier_lbl.text = _format_skill_tier_pill(sk)
		tier_lbl.add_theme_font_size_override("font_size", 10)
		tier_lbl.add_theme_color_override("font_color", _get_tier_color(sk_tier))
		row.add_child(tier_lbl)

		var role_pill := Label.new()
		role_pill.text = _data_str("role", role_aff, "name", role_aff.capitalize())
		role_pill.add_theme_font_size_override("font_size", 10)
		role_pill.add_theme_color_override("font_color", aff_col.lightened(0.25))
		row.add_child(role_pill)

		var st_info: Dictionary = _roster.get_equipped_skill_status(_state, soldier, sid)
		var st_code: String = str(st_info.get("status", "ready"))
		if st_code != "ready":
			var badge := Label.new()
			badge.text = _t("soldiers.skill_badge." + st_code)
			badge.add_theme_font_size_override("font_size", 10)
			badge.add_theme_color_override("font_color", COLOR_ACCENT_RED)
			row.add_child(badge)

		var u_btn := Button.new()
		u_btn.custom_minimum_size = Vector2(76, 26)
		u_btn.text = _t("soldiers.button.unequip")
		u_btn.pressed.connect(func() -> void:
			_play_sfx("ui_cancel")
			_show_feedback(_roster.unequip_skill(soldier, sid, _state))
			refresh_all()
		)
		row.add_child(u_btn)

		var tm: Node = _get_tooltip_manager()
		if tm != null and tm.has_method("bind_control"):
			tm.call("bind_control", card_row, func() -> Dictionary: return _build_skill_def_tooltip(sid, sk))
		card_row.add_child(_wrap_margin(row, 8, 4))
		v.add_child(card_row)

	card.add_child(_wrap_margin(v, 10, 8))
	return card


func _build_equipped_passives_card(soldier: Dictionary) -> Control:
	var card := _make_card(COLOR_TIER_PASSIVE)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)

	var eq_p: Array = soldier.get("equipped_passives", []) as Array
	var hdr := Label.new()
	hdr.text = _t("soldiers.header.equipped_passives", {"count": eq_p.size(), "max": RosterManager.MAX_EQUIPPED_PASSIVES})
	hdr.add_theme_font_size_override("font_size", 13)
	hdr.add_theme_color_override("font_color", COLOR_TIER_PASSIVE)
	v.add_child(hdr)

	if eq_p.is_empty():
		var empty_l := Label.new()
		empty_l.text = _t("soldiers.passives.empty")
		empty_l.add_theme_font_size_override("font_size", 11)
		empty_l.add_theme_color_override("font_color", Color(0.62, 0.78, 0.80))
		v.add_child(empty_l)

	var gd: Node = _get_game_data()
	for raw_pid: Variant in eq_p:
		var pid: String = str(raw_pid)
		var sk: Dictionary = gd.call("get_skill", pid) as Dictionary if gd != null else {}
		var role_aff: String = str(sk.get("role_affinity", "assault"))
		var card_row := _make_skill_accent_row(COLOR_TIER_PASSIVE)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var icon_tex: Texture2D = AssetLibrary.get_skill_icon(pid)
		if icon_tex != null:
			var it := TextureRect.new()
			it.custom_minimum_size = Vector2(26, 26)
			it.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			it.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			it.texture = icon_tex
			row.add_child(it)
		var nm := Label.new()
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nm.text = _data_str("skill", pid, "name", str(sk.get("name", pid)))
		nm.add_theme_font_size_override("font_size", 12)
		nm.add_theme_color_override("font_color", COLOR_TIER_PASSIVE.lightened(0.3))
		row.add_child(nm)
		var role_pill := Label.new()
		role_pill.text = _data_str("role", role_aff, "name", role_aff.capitalize())
		role_pill.add_theme_font_size_override("font_size", 10)
		role_pill.add_theme_color_override("font_color", AssetLibrary.get_role_color(role_aff).lightened(0.25))
		row.add_child(role_pill)
		var u_btn := Button.new()
		u_btn.custom_minimum_size = Vector2(76, 26)
		u_btn.text = _t("soldiers.button.unequip")
		u_btn.pressed.connect(func() -> void:
			_play_sfx("ui_cancel")
			_show_feedback(_roster.unequip_passive(soldier, pid, _state))
			refresh_all()
		)
		row.add_child(u_btn)
		var tm: Node = _get_tooltip_manager()
		if tm != null and tm.has_method("bind_control"):
			tm.call("bind_control", card_row, func() -> Dictionary: return _build_skill_def_tooltip(pid, sk))
		card_row.add_child(_wrap_margin(row, 8, 4))
		v.add_child(card_row)

	card.add_child(_wrap_margin(v, 10, 8))
	return card


func _build_skill_library_card(soldier: Dictionary) -> Control:
	var card := _make_card(Color(0.28, 0.48, 0.72))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)

	var hdr := Label.new()
	hdr.text = _t("soldiers.header.skill_library")
	hdr.add_theme_font_size_override("font_size", 13)
	hdr.add_theme_color_override("font_color", COLOR_ACCENT_CYAN)
	v.add_child(hdr)

	# Class color legend strip
	var legend := HBoxContainer.new()
	legend.add_theme_constant_override("separation", 10)
	for rid: String in ROLE_IDS:
		var rcol: Color = AssetLibrary.get_role_color(rid)
		var l_lbl := Label.new()
		l_lbl.text = _t("soldiers.legend.role_dot", {"role": _data_str("role", rid, "name", rid.capitalize())})
		l_lbl.add_theme_font_size_override("font_size", 10)
		l_lbl.add_theme_color_override("font_color", rcol.lightened(0.2))
		legend.add_child(l_lbl)
	v.add_child(legend)

	# Tier filter chips
	var tf_row := HBoxContainer.new()
	tf_row.add_theme_constant_override("separation", 6)
	for tf_id: String in SKILL_TIER_FILTERS:
		var fb := Button.new()
		fb.custom_minimum_size = Vector2(0, 26)
		fb.text = _t("skill.tier." + tf_id)
		var active: bool = (_skill_tier_filter == tf_id)
		UiButtonStyler.style_chip(fb, active, _get_tier_color(tf_id), 10.0, 4.0)
		fb.pressed.connect(func() -> void:
			_play_sfx("ui_click")
			_skill_tier_filter = tf_id
			refresh_all()
		)
		tf_row.add_child(fb)
	v.add_child(tf_row)

	var gd: Node = _get_game_data()
	var soldier_role: String = str(soldier.get("role", "assault"))
	var unlocked: Array = soldier.get("unlocked_skills", []) as Array
	var equipped: Array = soldier.get("equipped_skills", []) as Array
	var eq_passives: Array = soldier.get("equipped_passives", []) as Array
	var all_skills: Array = (gd.get("skills_by_id") as Dictionary).values() if gd != null else []

	var filtered: Array = []
	for raw_sk: Variant in all_skills:
		var sk: Dictionary = raw_sk as Dictionary
		var sid: String = str(sk.get("id", ""))
		if equipped.has(sid) or eq_passives.has(sid):
			continue
		var sk_tier: String = str(sk.get("skill_tier", "basic"))
		if _skill_tier_filter != "all" and sk_tier != _skill_tier_filter:
			continue
		filtered.append(sk)

	# Sort matching class first, then tier (consumable -> advanced -> basic -> passive)
	filtered.sort_custom(func(a: Variant, b: Variant) -> bool:
		var da: Dictionary = a as Dictionary
		var db: Dictionary = b as Dictionary
		var ma: bool = (str(da.get("role_affinity", "")) == soldier_role)
		var mb: bool = (str(db.get("role_affinity", "")) == soldier_role)
		if ma != mb:
			return ma
		var oa: int = int(TIER_ORDER.get(str(da.get("skill_tier", "basic")), 2))
		var ob: int = int(TIER_ORDER.get(str(db.get("skill_tier", "basic")), 2))
		if oa != ob:
			return oa < ob
		return str(da.get("id", "")) < str(db.get("id", ""))
	)

	for raw_sk: Variant in filtered:
		var sk: Dictionary = raw_sk as Dictionary
		var sid: String = str(sk.get("id", ""))
		var sk_tier: String = str(sk.get("skill_tier", "basic"))
		var role_aff: String = str(sk.get("role_affinity", soldier_role))
		var aff_col: Color = AssetLibrary.get_role_color(role_aff)
		var is_match: bool = (role_aff == soldier_role)
		var is_learned: bool = unlocked.has(sid)
		var check: Dictionary = _roster.can_learn_skill(soldier, sid) if not is_learned else {"ok": true}

		var card_row := _make_skill_accent_row(aff_col)
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_PASS
		row.add_theme_constant_override("separation", 6)

		var icon_tex: Texture2D = AssetLibrary.get_skill_icon(sid)
		if icon_tex != null:
			var it := TextureRect.new()
			it.mouse_filter = Control.MOUSE_FILTER_IGNORE
			it.custom_minimum_size = Vector2(24, 24)
			it.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			it.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			it.texture = icon_tex
			row.add_child(it)

		var nm := Label.new()
		nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nm.text = _data_str("skill", sid, "name", str(sk.get("name", sid)))
		nm.add_theme_font_size_override("font_size", 12)
		nm.add_theme_color_override("font_color", Color.WHITE if (is_learned or bool(check.get("ok", false))) else Color(0.62, 0.68, 0.78))
		row.add_child(nm)

		var match_lbl := Label.new()
		match_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		match_lbl.text = _t("soldiers.skill_badge.match_class") if is_match else _t("soldiers.skill_badge.cross_class")
		match_lbl.add_theme_font_size_override("font_size", 10)
		match_lbl.add_theme_color_override("font_color", COLOR_ACCENT_GOLD if is_match else Color(0.60, 0.70, 0.82))
		row.add_child(match_lbl)

		var tier_lbl := Label.new()
		tier_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tier_lbl.text = _format_skill_tier_pill(sk)
		tier_lbl.add_theme_font_size_override("font_size", 10)
		tier_lbl.add_theme_color_override("font_color", _get_tier_color(sk_tier))
		row.add_child(tier_lbl)

		var act_btn := Button.new()
		act_btn.custom_minimum_size = Vector2(104, 26)
		if is_learned:
			act_btn.text = _t("soldiers.button.equip")
			if sk_tier == "passive":
				act_btn.disabled = (eq_passives.size() >= RosterManager.MAX_EQUIPPED_PASSIVES)
			else:
				act_btn.disabled = (equipped.size() >= RosterManager.MAX_EQUIPPED_SKILLS)
			act_btn.pressed.connect(func() -> void:
				_play_sfx("ui_confirm")
				_show_feedback(_roster.equip_skill(soldier, sid, _state))
				refresh_all()
			)
		else:
			act_btn.text = _t("soldiers.button.learn", {"cost": int(sk.get("xp_cost", 40))})
			act_btn.disabled = not bool(check.get("ok", false))
			act_btn.pressed.connect(func() -> void:
				_play_sfx("ui_confirm")
				_show_feedback(_roster.learn_skill(soldier, sid, _state))
				refresh_all()
			)
		row.add_child(act_btn)

		var tm: Node = _get_tooltip_manager()
		if tm != null and tm.has_method("bind_control"):
			tm.call("bind_control", card_row, func() -> Dictionary: return _build_skill_def_tooltip(sid, sk))
		card_row.add_child(_wrap_margin(row, 8, 4))
		v.add_child(card_row)

	card.add_child(_wrap_margin(v, 10, 8))
	return card


func _make_skill_accent_row(accent_col: Color) -> PanelContainer:
	var p := PanelContainer.new()
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.075, 0.140, 0.225)
	box.border_color = Color(accent_col.r, accent_col.g, accent_col.b, 0.72)
	box.border_width_left = 5
	box.border_width_top = 1
	box.border_width_right = 1
	box.border_width_bottom = 1
	box.corner_radius_top_left = 6
	box.corner_radius_top_right = 6
	box.corner_radius_bottom_left = 6
	box.corner_radius_bottom_right = 6
	p.add_theme_stylebox_override("panel", box)
	p.mouse_filter = Control.MOUSE_FILTER_PASS
	return p


func _get_tier_color(tier_id: String) -> Color:
	match tier_id:
		"consumable":
			return COLOR_TIER_CONSUMABLE
		"advanced":
			return COLOR_TIER_ADVANCED
		"passive":
			return COLOR_TIER_PASSIVE
		"basic":
			return COLOR_TIER_BASIC
		_:
			return COLOR_ACCENT_CYAN


func _format_skill_tier_pill(sk: Dictionary) -> String:
	var tier_id: String = str(sk.get("skill_tier", "basic"))
	var cd: int = int(sk.get("cooldown", 0))
	if tier_id == "consumable":
		return _t("skill.pill.consumable_nocd")
	if tier_id == "advanced" and cd > 0:
		return _t("skill.pill.advanced_cd", {"count": cd})
	return _t("skill.tier." + tier_id)


# ------------------------------------------------------------------------------
# Bottom Shared Inventory Tray
# ------------------------------------------------------------------------------

func _refresh_inventory_tray() -> void:
	_tray_header.text = _t("soldiers.header.storage")
	_tray_hint.text = _t("drag.tray_hint")

	_clear_children(_filter_hbox)
	for fid: String in FILTER_IDS:
		var fbtn := Button.new()
		fbtn.custom_minimum_size = Vector2(0, 26)
		fbtn.text = _t("soldiers.filter." + fid)
		var active: bool = (_inventory_filter == fid)
		UiButtonStyler.style_chip(fbtn, active, COLOR_ACCENT_CYAN, 12.0, 4.0)
		fbtn.pressed.connect(func() -> void:
			_play_sfx("ui_click")
			_inventory_filter = fid
			_refresh_inventory_tray()
		)
		_filter_hbox.add_child(fbtn)

	_clear_children(_tray_items_hbox)
	_inventory_tiles.clear()
	var gd: Node = _get_game_data()
	var soldier: Dictionary = _state.get_soldier(_selected_soldier_id)

	var keys: Array = _state.storage.keys()
	keys.sort()
	var count_shown: int = 0
	for raw_mid: Variant in keys:
		var mid: String = str(raw_mid)
		var qty: int = int(_state.storage.get(mid, 0))
		if qty <= 0:
			continue
		var mdef: Dictionary = gd.call("get_manufacturable", mid) as Dictionary if gd != null else {}
		if mdef.is_empty():
			continue
		var cat: String = str(mdef.get("category", ""))
		if not ["weapon", "armor", "consumable"].has(cat):
			continue
		if _inventory_filter != "all" and cat != _inventory_filter:
			continue

		var tile := InventoryItemTile.new()
		var payload: Dictionary = {"kind": cat, "item_id": mid, "source": "inventory"}
		var title: String = _data_str("manufacturable", mid, "name", str(mdef.get("name", mid)))
		var sub: String = _format_compact_gear_stat(mdef)
		var accent: Color = COLOR_ACCENT_GOLD if cat == "weapon" else (COLOR_ACCENT_CYAN if cat == "armor" else COLOR_ACCENT_GREEN)
		tile.setup_tile(
			payload,
			title,
			sub,
			AssetLibrary.get_manufacturable_icon(mid, mdef),
			qty,
			accent,
			func() -> Dictionary: return _build_item_tooltip(mid, mdef, soldier),
			cat in ["weapon", "armor"]
		)
		tile.drag_started.connect(_on_any_drag_started)
		tile.drag_ended.connect(_on_any_drag_ended)
		tile.quick_equip_requested.connect(_on_quick_equip)
		_tray_items_hbox.add_child(tile)
		_inventory_tiles.append(tile)
		count_shown += 1

	if count_shown == 0:
		var empty_l := Label.new()
		empty_l.text = _t("soldiers.storage_empty")
		empty_l.add_theme_font_size_override("font_size", 12)
		empty_l.add_theme_color_override("font_color", Color(0.58, 0.72, 0.86))
		_tray_items_hbox.add_child(empty_l)


# ------------------------------------------------------------------------------
# Drag-and-Drop Handlers
# ------------------------------------------------------------------------------

func _on_any_drag_started(payload: Dictionary) -> void:
	if _weapon_slot != null:
		_weapon_slot.set_drag_highlight(payload)
	if _armor_slot != null:
		_armor_slot.set_drag_highlight(payload)


func _on_any_drag_ended() -> void:
	if _weapon_slot != null:
		_weapon_slot.set_drag_highlight({})
	if _armor_slot != null:
		_armor_slot.set_drag_highlight({})


func _on_slot_item_dropped(slot_id: String, payload: Dictionary) -> void:
	_on_any_drag_ended()
	var soldier: Dictionary = _state.get_soldier(_selected_soldier_id)
	if soldier.is_empty():
		return
	var item_id: String = str(payload.get("item_id", ""))
	if slot_id == "weapon":
		_show_feedback(_roster.equip_soldier_weapon(_state, soldier, item_id))
	elif slot_id == "armor":
		_show_feedback(_roster.equip_soldier_armor(_state, soldier, item_id))
	refresh_all()


func _on_slot_unequip(slot_id: String) -> void:
	var soldier: Dictionary = _state.get_soldier(_selected_soldier_id)
	if soldier.is_empty():
		return
	if slot_id == "weapon":
		_show_feedback(_roster.equip_soldier_weapon(_state, soldier, ""))
	elif slot_id == "armor":
		_show_feedback(_roster.equip_soldier_armor(_state, soldier, ""))
	refresh_all()


func _on_tray_unequip(slot_id: String, _payload: Dictionary) -> void:
	_on_slot_unequip(slot_id)


func _on_quick_equip(payload: Dictionary) -> void:
	var kind: String = str(payload.get("kind", ""))
	if kind == "weapon" or kind == "armor":
		_on_slot_item_dropped(kind, payload)


# ------------------------------------------------------------------------------
# Tooltips & Formatting
# ------------------------------------------------------------------------------

func _build_item_tooltip(item_id: String, item_def: Dictionary, soldier: Dictionary) -> Dictionary:
	var title: String = _data_str("manufacturable", item_id, "name", str(item_def.get("name", item_id)))
	var cat: String = str(item_def.get("category", ""))
	var summary: String = _format_compact_gear_stat(item_def)
	var details_lines: Array[String] = []
	var desc: String = _data_str("manufacturable", item_id, "description", str(item_def.get("description", "")))
	if not desc.is_empty():
		details_lines.append(desc)
	if cat in ["weapon", "armor"] and not soldier.is_empty():
		var eq_id: String = str(soldier.get("weapon_id" if cat == "weapon" else "armor_id", ""))
		if not eq_id.is_empty() and eq_id != item_id:
			var gd: Node = _get_game_data()
			var eq_def: Dictionary = gd.call("get_manufacturable", eq_id) as Dictionary if gd != null else {}
			details_lines.append(_t("drag.tooltip.compare", {
				"item": _data_str("manufacturable", eq_id, "name", eq_id),
				"stats": _format_compact_gear_stat(eq_def),
			}))
	return {
		"title": title,
		"summary": summary,
		"details": "\n".join(details_lines),
		"accent_color": COLOR_ACCENT_GOLD if cat == "weapon" else COLOR_ACCENT_CYAN,
	}


func _build_skill_def_tooltip(skill_id: String, sk: Dictionary) -> Dictionary:
	var title: String = _data_str("skill", skill_id, "name", str(sk.get("name", skill_id)))
	var desc: String = _data_str("skill", skill_id, "description", str(sk.get("description", "")))
	var req_parts: Array[String] = []
	var reqs: Dictionary = sk.get("attribute_requirements", {}) as Dictionary
	for rk: Variant in reqs:
		var rks: String = str(rk)
		req_parts.append("%s %d" % [_t("term.tech" if rks == "tech" else "term.attr." + rks, {}, "attribute"), int(reqs[rk])])
	var tag_parts: Array[String] = []
	for raw_t: Variant in sk.get("action_tags", []):
		tag_parts.append(_t("term.tag." + str(raw_t), {}, "action_tag"))
	var details: String = _t("soldiers.tooltip.skill_details", {
		"bonus": int(sk.get("skill_bonus", 0)),
		"scaling": _t("skill.scaling." + str(sk.get("scaling_mode", "primary_only"))),
		"reqs": ", ".join(req_parts) if not req_parts.is_empty() else "-",
		"tags": ", ".join(tag_parts),
	})
	return {
		"title": title,
		"summary": desc,
		"details": details,
		"accent_color": COLOR_ACCENT_CYAN,
	}


func _format_compact_gear_stat(item: Dictionary) -> String:
	var stats: Dictionary = item.get("stats", {}) as Dictionary
	var parts: Array[String] = []
	var gb: int = int(stats.get("gear_bonus", 0))
	if gb > 0:
		parts.append(_t("drag.stat.bonus", {"val": gb}))
	var hp_b: int = int(stats.get("max_hp_bonus", 0))
	if hp_b > 0:
		parts.append(_t("base.gear_stat.max_hp", {"val": hp_b}))
	var dr: int = int(stats.get("fail_damage_reduction", 0))
	if dr > 0:
		parts.append(_t("base.gear_stat.fail_dr", {"val": dr}))
	return " · ".join(parts)


func _can_soldier_afford_any_upgrade(soldier: Dictionary) -> bool:
	var xp: int = int(soldier.get("xp", 0))
	var attrs: Dictionary = soldier.get("attributes", {}) as Dictionary
	for ak: String in RosterManager.SOLDIER_ATTRS:
		var lvl: int = int(attrs.get(ak, 1))
		if lvl < RosterManager.MAX_ATTR and xp >= RosterManager.get_attribute_upgrade_cost(lvl):
			return true
	return false


func _get_soldier_role_label(soldier: Dictionary) -> String:
	var role_key: String = str(soldier.get("role_key", ""))
	if not role_key.is_empty():
		return _t(role_key, {}, "role")
	var role_id: String = str(soldier.get("role", "assault"))
	return _data_str("role", role_id, "name", role_id.capitalize())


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
