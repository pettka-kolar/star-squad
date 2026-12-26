# res://scripts/ui/floating_popup_layer.gd
# Non-blocking floating popup overlay for tactile combat/loot feedback (damage, XP, Credits, Tech, KO).
# Binds tweens to each popup and guarantees zero orphan nodes or stale callbacks via clear_all().
class_name FloatingPopupLayer
extends Control

const OUTLINE_COLOR := Color(0.063, 0.098, 0.157, 1.0) # #101928

const STYLE_COLORS: Dictionary = {
	"damage": Color(1.000, 0.302, 0.369), # #FF4D5E
	"ko": Color(1.000, 0.250, 0.350),
	"xp": Color(0.000, 0.831, 1.000),     # #00D4FF
	"credits": Color(1.000, 0.820, 0.400), # #FFD166
	"success": Color(0.478, 0.898, 0.510), # #7AE582
	"tech": Color(0.878, 0.251, 0.984),    # #E040FB
	"analyzed": Color(1.000, 0.718, 0.012), # #FFB703
	"info": Color(0.920, 0.960, 1.000),
}

var _active_tweens: Array[Tween] = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _exit_tree() -> void:
	clear_all()


func spawn_popup(text: String, global_pos: Vector2, style: String = "info", delay: float = 0.0) -> Control:
	var lbl := Label.new()
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.text = text
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.z_index = 40

	var font_color: Color = STYLE_COLORS.get(style, STYLE_COLORS["info"]) as Color
	var outline_color: Color = Color(1.000, 0.820, 0.400) if style == "ko" else OUTLINE_COLOR
	var font_size: int = 24 if style == "ko" else (20 if style in ["damage", "tech", "success"] else 17)

	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", font_color)
	lbl.add_theme_color_override("font_outline_color", outline_color)
	lbl.add_theme_constant_override("outline_size", 5)

	add_child(lbl)

	var local_pos: Vector2 = global_pos - global_position
	var start_pos: Vector2 = local_pos + Vector2(-70.0, -14.0)
	lbl.custom_minimum_size = Vector2(140.0, 28.0)
	lbl.position = start_pos
	lbl.pivot_offset = Vector2(70.0, 14.0)
	lbl.scale = Vector2(0.7, 0.7)
	lbl.modulate.a = 0.0 if delay > 0.0 else 1.0

	if is_inside_tree():
		var tw: Tween = lbl.create_tween()
		_active_tweens.append(tw)
		if delay > 0.0:
			tw.tween_interval(delay)
		tw.tween_property(lbl, "modulate:a", 1.0, 0.05)
		tw.parallel().tween_property(lbl, "scale", Vector2(1.15, 1.15), 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(lbl, "position:y", start_pos.y - 42.0, 0.90).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(lbl, "scale", Vector2(1.0, 1.0), 0.12)
		tw.tween_property(lbl, "modulate:a", 0.0, 0.38)
		tw.tween_callback(_finish_popup.bind(lbl, tw))

	return lbl


func clear_all() -> void:
	for tw: Tween in _active_tweens:
		if tw != null and tw.is_valid():
			tw.kill()
	_active_tweens.clear()

	var children: Array[Node] = get_children()
	for child: Node in children:
		remove_child(child)
		child.free()


func _finish_popup(lbl: Label, tw: Tween) -> void:
	_active_tweens.erase(tw)
	if is_instance_valid(lbl):
		if lbl.get_parent() == self:
			remove_child(lbl)
		lbl.queue_free()
