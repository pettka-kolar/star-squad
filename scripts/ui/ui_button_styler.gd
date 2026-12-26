# res://scripts/ui/ui_button_styler.gd
# Shared button StyleBoxFlat helper guaranteeing identical content margins and border widths
# across normal, hover, pressed, focus, and disabled states so text never shifts or clips.
class_name UiButtonStyler
extends RefCounted

const DEFAULT_CYAN := Color(0.000, 0.831, 1.000)
const DEFAULT_GOLD := Color(1.000, 0.820, 0.400)
const DEFAULT_CARD_BG := Color(0.102, 0.184, 0.294)
const DEFAULT_ACTIVE_BG := Color(0.082, 0.295, 0.425)


static func make_box(
	bg: Color,
	border: Color,
	border_w: int = 2,
	radius: int = 7,
	pad_x: float = 12.0,
	pad_y: float = 6.0,
	draw_center: bool = true
) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.draw_center = draw_center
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
	box.content_margin_left = pad_x
	box.content_margin_right = pad_x
	box.content_margin_top = pad_y
	box.content_margin_bottom = pad_y
	return box


static func style_button(
	btn: Button,
	bg: Color,
	border: Color,
	hover_bg: Color,
	hover_border: Color = DEFAULT_CYAN,
	pressed_bg: Color = DEFAULT_ACTIVE_BG,
	pressed_border: Color = DEFAULT_GOLD,
	border_w: int = 2,
	radius: int = 7,
	pad_x: float = 12.0,
	pad_y: float = 6.0
) -> void:
	if btn == null:
		return
	btn.add_theme_stylebox_override("normal", make_box(bg, border, border_w, radius, pad_x, pad_y))
	btn.add_theme_stylebox_override("hover", make_box(hover_bg, hover_border, border_w, radius, pad_x, pad_y))
	btn.add_theme_stylebox_override("pressed", make_box(pressed_bg, pressed_border, border_w, radius, pad_x, pad_y))
	btn.add_theme_stylebox_override("focus", make_box(bg, hover_border, border_w, radius, pad_x, pad_y, false))


static func style_button_with_disabled(
	btn: Button,
	bg: Color,
	border: Color,
	hover_bg: Color,
	hover_border: Color,
	pressed_bg: Color,
	pressed_border: Color,
	disabled_bg: Color,
	disabled_border: Color,
	border_w: int = 2,
	radius: int = 7,
	pad_x: float = 12.0,
	pad_y: float = 6.0
) -> void:
	if btn == null:
		return
	style_button(btn, bg, border, hover_bg, hover_border, pressed_bg, pressed_border, border_w, radius, pad_x, pad_y)
	btn.add_theme_stylebox_override("disabled", make_box(disabled_bg, disabled_border, border_w, radius, pad_x, pad_y))


static func style_chip(
	btn: Button,
	is_active: bool,
	active_border: Color = DEFAULT_CYAN,
	pad_x: float = 12.0,
	pad_y: float = 5.0
) -> void:
	if btn == null:
		return
	var bg: Color = Color(0.10, 0.30, 0.44) if is_active else DEFAULT_CARD_BG
	var bd: Color = active_border if is_active else Color(0.24, 0.38, 0.54, 0.85)
	style_button(btn, bg, bd, bg.lightened(0.08), active_border, DEFAULT_ACTIVE_BG, DEFAULT_GOLD, 2, 6, pad_x, pad_y)
	btn.add_theme_color_override("font_color", Color.WHITE if is_active else Color(0.88, 0.94, 1.0))
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_color_override("font_pressed_color", DEFAULT_GOLD)


static func style_card_button(
	btn: Button,
	bg: Color,
	border: Color,
	is_selected: bool = false,
	radius: int = 8,
	pad_x: float = 10.0,
	pad_y: float = 6.0
) -> void:
	if btn == null:
		return
	var normal_border: Color = border.lightened(0.12) if is_selected else border
	style_button(btn, bg, normal_border, bg.lightened(0.08), DEFAULT_CYAN, bg.darkened(0.06), DEFAULT_GOLD, 2, radius, pad_x, pad_y)
