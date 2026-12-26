# res://scripts/ui/equipment_drag_slot.gd
# Tactile Equipment Drop Slot supporting Godot 4 native drag-and-drop,
# category filtering, compatible drag-highlight glow, punchy pop Tween,
# quick-unequip button, and dragging an equipped item back to the inventory tray.
class_name EquipmentDropSlot
extends PanelContainer

signal item_dropped(slot_id: String, payload: Dictionary)
signal unequip_requested(slot_id: String)
signal drag_started(payload: Dictionary)
signal drag_ended

const COLOR_SLOT_EMPTY := Color(0.068, 0.125, 0.212)
const COLOR_SLOT_FILLED := Color(0.112, 0.205, 0.325)
const COLOR_ACCENT_CYAN := Color(0.000, 0.831, 1.000)
const COLOR_ACCENT_GOLD := Color(1.000, 0.820, 0.400)
const COLOR_MUTED_BORDER := Color(0.26, 0.38, 0.54, 0.72)

var slot_id: String = ""
var accepted_kinds: Array[String] = []
var empty_label: String = ""
var allow_drop: bool = true

var _equipped_item_id: String = ""
var _equipped_kind: String = ""
var _equipped_name: String = ""
var _equipped_sub: String = ""
var _equipped_icon: Texture2D
var _dragging: bool = false
var _pop_tween: Tween


func _exit_tree() -> void:
	if _pop_tween != null and _pop_tween.is_valid():
		_pop_tween.kill()
	_pop_tween = null


func configure_slot(p_slot_id: String, p_accepted_kinds: Array, p_empty_label: String, p_allow_drop: bool = true) -> void:
	slot_id = p_slot_id
	accepted_kinds.clear()
	for raw_k: Variant in p_accepted_kinds:
		accepted_kinds.append(str(raw_k))
	empty_label = p_empty_label
	allow_drop = p_allow_drop
	custom_minimum_size = Vector2(210, 82)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_rebuild_visuals()


func set_equipped(
	item_id: String,
	item_kind: String,
	item_name: String,
	item_sub: String,
	icon_tex: Texture2D,
	tooltip_provider: Variant = null
) -> void:
	_equipped_item_id = item_id
	_equipped_kind = item_kind
	_equipped_name = item_name
	_equipped_sub = item_sub
	_equipped_icon = icon_tex
	_rebuild_visuals()
	if tooltip_provider != null:
		var tm: Node = _get_tooltip_manager()
		if tm != null and tm.has_method("bind_control"):
			tm.call("bind_control", self, tooltip_provider)


func clear_slot(tooltip_provider: Variant = null) -> void:
	_equipped_item_id = ""
	_equipped_kind = ""
	_equipped_name = ""
	_equipped_sub = ""
	_equipped_icon = null
	_rebuild_visuals()
	if tooltip_provider != null:
		var tm: Node = _get_tooltip_manager()
		if tm != null and tm.has_method("bind_control"):
			tm.call("bind_control", self, tooltip_provider)


func set_drag_highlight(payload: Dictionary) -> void:
	if payload.is_empty():
		modulate = Color.WHITE
		_apply_border(COLOR_ACCENT_CYAN if not _equipped_item_id.is_empty() else COLOR_MUTED_BORDER, 2 if not _equipped_item_id.is_empty() else 1)
		return
	var kind: String = str(payload.get("kind", ""))
	if allow_drop and accepted_kinds.has(kind):
		modulate = Color.WHITE
		_apply_border(COLOR_ACCENT_CYAN, 3)
	else:
		modulate = Color(0.65, 0.68, 0.75, 0.62)
		_apply_border(COLOR_MUTED_BORDER, 1)


func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
	if not allow_drop:
		return false
	if typeof(data) != TYPE_DICTIONARY:
		return false
	var d: Dictionary = data as Dictionary
	var kind: String = str(d.get("kind", ""))
	var item_id: String = str(d.get("item_id", ""))
	if item_id.is_empty():
		return false
	return accepted_kinds.has(kind)


func _drop_data(_at_position: Vector2, data: Variant) -> void:
	if not _can_drop_data(_at_position, data):
		return
	var payload: Dictionary = (data as Dictionary).duplicate(true)
	_play_sfx("ui_confirm")
	_play_pop_tween()
	item_dropped.emit(slot_id, payload)


func _get_drag_data(_at_position: Vector2) -> Variant:
	if not allow_drop or _equipped_item_id.is_empty():
		return null
	_dragging = true
	var payload: Dictionary = {
		"kind": _equipped_kind,
		"item_id": _equipped_item_id,
		"source": "slot",
		"slot_id": slot_id,
	}
	set_drag_preview(_make_drag_preview())
	_play_sfx("ui_click")
	drag_started.emit(payload.duplicate(true))
	return payload


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END and _dragging:
		_dragging = false
		drag_ended.emit()


func _rebuild_visuals() -> void:
	for child: Node in get_children():
		remove_child(child)
		child.queue_free()

	var is_filled: bool = not _equipped_item_id.is_empty()
	_apply_border(COLOR_ACCENT_CYAN if is_filled else COLOR_MUTED_BORDER, 2 if is_filled else 1)

	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 8)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	add_child(margin)

	var hbox := HBoxContainer.new()
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_theme_constant_override("separation", 10)
	margin.add_child(hbox)

	if not is_filled:
		var lbl := Label.new()
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.text = empty_label
		lbl.add_theme_font_size_override("font_size", 12)
		lbl.add_theme_color_override("font_color", Color(0.56, 0.70, 0.86))
		hbox.add_child(lbl)
		return

	if _equipped_icon != null:
		var icon := TextureRect.new()
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.custom_minimum_size = Vector2(46, 46)
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.texture = _equipped_icon
		hbox.add_child(icon)

	var vbox := VBoxContainer.new()
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	vbox.add_theme_constant_override("separation", 2)
	hbox.add_child(vbox)

	var name_lbl := Label.new()
	name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_lbl.text = _equipped_name
	name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_lbl.add_theme_font_size_override("font_size", 13)
	name_lbl.add_theme_color_override("font_color", Color.WHITE)
	vbox.add_child(name_lbl)

	if not _equipped_sub.is_empty():
		var sub_lbl := Label.new()
		sub_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sub_lbl.text = _equipped_sub
		sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		sub_lbl.add_theme_font_size_override("font_size", 11)
		sub_lbl.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
		vbox.add_child(sub_lbl)

	if allow_drop:
		var x_btn := Button.new()
		x_btn.custom_minimum_size = Vector2(28, 28)
		x_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		x_btn.text = _t("drag.unequip_x")
		x_btn.pressed.connect(func() -> void:
			_play_sfx("ui_cancel")
			unequip_requested.emit(slot_id)
		)
		hbox.add_child(x_btn)


func _apply_border(border_color: Color, border_w: int) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = COLOR_SLOT_FILLED if not _equipped_item_id.is_empty() else COLOR_SLOT_EMPTY
	box.border_color = border_color
	box.border_width_left = border_w
	box.border_width_top = border_w
	box.border_width_right = border_w
	box.border_width_bottom = border_w
	box.corner_radius_top_left = 8
	box.corner_radius_top_right = 8
	box.corner_radius_bottom_left = 8
	box.corner_radius_bottom_right = 8
	add_theme_stylebox_override("panel", box)


func _play_pop_tween() -> void:
	if DisplayServer.get_name().to_lower() == "headless" or not is_inside_tree():
		return
	if _pop_tween != null and _pop_tween.is_valid():
		_pop_tween.kill()
	pivot_offset = size * 0.5
	scale = Vector2.ONE
	_pop_tween = create_tween()
	_pop_tween.tween_property(self, "scale", Vector2(1.08, 1.08), 0.08)
	_pop_tween.tween_property(self, "scale", Vector2.ONE, 0.12)


func _make_drag_preview() -> Control:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.custom_minimum_size = Vector2(56, 56)
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.06, 0.14, 0.24, 0.94)
	box.border_color = COLOR_ACCENT_GOLD
	box.border_width_left = 2
	box.border_width_top = 2
	box.border_width_right = 2
	box.border_width_bottom = 2
	box.corner_radius_top_left = 10
	box.corner_radius_top_right = 10
	box.corner_radius_bottom_left = 10
	box.corner_radius_bottom_right = 10
	panel.add_theme_stylebox_override("panel", box)
	if _equipped_icon != null:
		var icon_rect := TextureRect.new()
		icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon_rect.custom_minimum_size = Vector2(44, 44)
		icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon_rect.texture = _equipped_icon
		panel.add_child(icon_rect)
	return panel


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


func _t(key: String) -> String:
	var loc: Node = _get_loc()
	if loc != null and loc.has_method("t"):
		return str(loc.call("t", key))
	if key == "drag.unequip_x":
		return "×"
	return key
