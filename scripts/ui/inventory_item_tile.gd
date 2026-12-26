# res://scripts/ui/inventory_item_tile.gd
# Draggable card tile for the shared bottom inventory tray on Soldiers & Interceptors screens.
# Supports native Godot drag-and-drop plus double-click / right-click quick-equip fallback.
class_name InventoryItemTile
extends PanelContainer

signal drag_started(payload: Dictionary)
signal drag_ended
signal quick_equip_requested(payload: Dictionary)

const COLOR_TILE_BG := Color(0.102, 0.184, 0.294)
const COLOR_ACCENT_CYAN := Color(0.000, 0.831, 1.000)
const COLOR_ACCENT_GOLD := Color(1.000, 0.820, 0.400)

var _payload: Dictionary = {}
var _icon_tex: Texture2D
var _draggable: bool = true
var _dragging: bool = false


func setup_tile(
	payload: Dictionary,
	title: String,
	badge_text: String,
	icon_tex: Texture2D,
	qty: int = -1,
	accent_color: Color = COLOR_ACCENT_CYAN,
	tooltip_provider: Variant = null,
	draggable: bool = true
) -> void:
	_payload = payload.duplicate(true)
	_icon_tex = icon_tex
	_draggable = draggable
	custom_minimum_size = Vector2(182, 86)
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if draggable else Control.CURSOR_ARROW
	add_theme_stylebox_override("panel", _make_box(COLOR_TILE_BG, accent_color.lerp(Color(0.25, 0.40, 0.56), 0.35), 2, 8))

	for child: Node in get_children():
		remove_child(child)
		child.queue_free()

	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 8)
	margin.add_theme_constant_override("margin_right", 8)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 6)
	add_child(margin)

	var hbox := HBoxContainer.new()
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_theme_constant_override("separation", 8)
	margin.add_child(hbox)

	if icon_tex != null:
		var icon := TextureRect.new()
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.custom_minimum_size = Vector2(40, 40)
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.texture = icon_tex
		hbox.add_child(icon)

	var vbox := VBoxContainer.new()
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	vbox.add_theme_constant_override("separation", 2)
	hbox.add_child(vbox)

	var top_row := HBoxContainer.new()
	top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(top_row)

	var title_lbl := Label.new()
	title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.text = title
	title_lbl.clip_text = true
	title_lbl.add_theme_font_size_override("font_size", 12)
	title_lbl.add_theme_color_override("font_color", Color.WHITE)
	top_row.add_child(title_lbl)

	if qty >= 0:
		var qty_lbl := Label.new()
		qty_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		qty_lbl.text = _t("drag.qty_badge", {"count": qty})
		qty_lbl.add_theme_font_size_override("font_size", 11)
		qty_lbl.add_theme_color_override("font_color", COLOR_ACCENT_GOLD)
		top_row.add_child(qty_lbl)

	if not badge_text.is_empty():
		var badge_lbl := Label.new()
		badge_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge_lbl.text = badge_text
		badge_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		badge_lbl.add_theme_font_size_override("font_size", 10)
		badge_lbl.add_theme_color_override("font_color", Color(0.76, 0.88, 1.0))
		vbox.add_child(badge_lbl)

	if not draggable:
		modulate = Color(0.65, 0.68, 0.76, 0.78)

	if tooltip_provider != null:
		var tm: Node = _get_tooltip_manager()
		if tm != null and tm.has_method("bind_control"):
			tm.call("bind_control", self, tooltip_provider)


func get_payload() -> Dictionary:
	return _payload.duplicate(true)


func trigger_quick_equip() -> void:
	if not _draggable or _payload.is_empty():
		return
	_play_sfx("ui_click")
	quick_equip_requested.emit(_payload.duplicate(true))


func _get_drag_data(_at_position: Vector2) -> Variant:
	if not _draggable or _payload.is_empty():
		return null
	_dragging = true
	var preview := _make_drag_preview()
	set_drag_preview(preview)
	_play_sfx("ui_click")
	drag_started.emit(_payload.duplicate(true))
	return _payload.duplicate(true)


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END and _dragging:
		_dragging = false
		drag_ended.emit()


func _gui_input(event: InputEvent) -> void:
	if not _draggable:
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed and ((mb.button_index == MOUSE_BUTTON_LEFT and mb.double_click) or mb.button_index == MOUSE_BUTTON_RIGHT):
			trigger_quick_equip()
			accept_event()


func _make_drag_preview() -> Control:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.custom_minimum_size = Vector2(60, 60)
	panel.add_theme_stylebox_override("panel", _make_box(Color(0.06, 0.14, 0.24, 0.94), COLOR_ACCENT_CYAN, 2, 10))
	if _icon_tex != null:
		var icon_rect := TextureRect.new()
		icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon_rect.custom_minimum_size = Vector2(48, 48)
		icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon_rect.texture = _icon_tex
		panel.add_child(icon_rect)
	return panel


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


func _t(key: String, params: Dictionary = {}) -> String:
	var loc: Node = _get_loc()
	if loc != null and loc.has_method("t"):
		return str(loc.call("t", key, params))
	return key
