# res://scripts/autoload/tooltip_manager.gd
# Live Shift-Expandable Tooltip System (CanvasLayer overlay).
# Allows any Control to bind a static Dictionary or live Callable returning:
#   { "title": String, "summary": String, "details": String, "accent_color": Color }
# Holding Shift mid-hover immediately expands/collapses the detailed formula section.
extends Node

const OVERLAY_SCENE_PATH: String = "res://scenes/ui/tooltip_overlay.tscn"
const CURSOR_OFFSET: Vector2 = Vector2(18.0, 20.0)
const VIEWPORT_MARGIN: float = 12.0
const DEFAULT_ACCENT: Color = Color(0.0, 0.831373, 1.0, 0.85)
const DEFAULT_BG: Color = Color(0.0509804, 0.0980392, 0.168627, 0.96)

var _overlay: CanvasLayer
var _panel: PanelContainer
var _title_label: Label
var _summary_label: Label
var _details_sep: HSeparator
var _details_label: Label
var _hint_label: Label

var _bound_providers: Dictionary = {} # instance_id -> Variant (Dictionary or Callable)
var _bound_controls: Dictionary = {} # instance_id -> WeakRef
var _active_control_id: int = 0
var _active_data: Dictionary = {}
var _anchor_pos: Vector2 = Vector2.ZERO
var _showing: bool = false
var _expanded: bool = false


func _ready() -> void:
	_ensure_overlay()
	var loc: Node = _get_loc()
	if loc != null and loc.has_signal("locale_changed") and not loc.is_connected("locale_changed", _on_locale_changed):
		loc.connect("locale_changed", _on_locale_changed)


func _exit_tree() -> void:
	var loc: Node = _get_loc()
	if loc != null and loc.has_signal("locale_changed") and loc.is_connected("locale_changed", _on_locale_changed):
		loc.disconnect("locale_changed", _on_locale_changed)
	_bound_providers.clear()
	_bound_controls.clear()


func _ensure_overlay() -> void:
	if _overlay != null:
		return
	var packed: PackedScene = ResourceLoader.load(OVERLAY_SCENE_PATH) as PackedScene
	if packed == null:
		push_warning("TooltipManager: Failed to load " + OVERLAY_SCENE_PATH)
		return
	_overlay = packed.instantiate() as CanvasLayer
	add_child(_overlay)
	_panel = _overlay.get_node("TooltipPanel") as PanelContainer
	_title_label = _panel.get_node("TooltipMargin/TooltipVBox/TitleLabel") as Label
	_summary_label = _panel.get_node("TooltipMargin/TooltipVBox/SummaryLabel") as Label
	_details_sep = _panel.get_node("TooltipMargin/TooltipVBox/DetailsSep") as HSeparator
	_details_label = _panel.get_node("TooltipMargin/TooltipVBox/DetailsLabel") as Label
	_hint_label = _panel.get_node("TooltipMargin/TooltipVBox/HintLabel") as Label
	_panel.visible = false


func _input(event: InputEvent) -> void:
	if not _showing:
		return
	if event is InputEventKey:
		var ek: InputEventKey = event as InputEventKey
		if not ek.echo and ek.keycode == KEY_SHIFT:
			set_shift_expanded(ek.pressed)
	elif event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		_anchor_pos = mm.position
		_reposition_panel()


func bind_control(control: Control, provider: Variant) -> void:
	if control == null:
		return
	_ensure_overlay()
	var cid: int = control.get_instance_id()
	control.tooltip_text = ""
	_bound_providers[cid] = provider
	_bound_controls[cid] = weakref(control)

	var on_enter := _on_control_mouse_entered.bind(cid)
	if not control.mouse_entered.is_connected(on_enter):
		control.mouse_entered.connect(on_enter)
	var on_exit := _on_control_mouse_exited.bind(cid)
	if not control.mouse_exited.is_connected(on_exit):
		control.mouse_exited.connect(on_exit)
	var on_vis := _on_control_visibility_changed.bind(cid)
	if not control.visibility_changed.is_connected(on_vis):
		control.visibility_changed.connect(on_vis)
	var on_tree := _on_control_tree_exiting.bind(cid)
	if not control.tree_exiting.is_connected(on_tree):
		control.tree_exiting.connect(on_tree)


func unbind_control(control: Control) -> void:
	if control == null:
		return
	var cid: int = control.get_instance_id()
	_bound_providers.erase(cid)
	_bound_controls.erase(cid)
	if _active_control_id == cid:
		hide_tooltip()


func show_tooltip(data: Dictionary, anchor_pos: Vector2 = Vector2.ZERO) -> void:
	_ensure_overlay()
	if _panel == null:
		return
	var title: String = str(data.get("title", ""))
	var summary: String = str(data.get("summary", ""))
	var details: String = str(data.get("details", ""))
	if title.is_empty() and summary.is_empty() and details.is_empty():
		hide_tooltip()
		return

	_active_data = data.duplicate(true)
	_anchor_pos = anchor_pos
	_showing = true
	_expanded = Input.is_key_pressed(KEY_SHIFT)
	_apply_content_and_style()
	_panel.visible = true
	_reposition_panel()


func hide_tooltip() -> void:
	_showing = false
	_expanded = false
	_active_control_id = 0
	_active_data.clear()
	if _panel != null:
		_panel.visible = false


func set_shift_expanded(expanded: bool) -> void:
	if not _showing:
		_expanded = false
		return
	var details: String = str(_active_data.get("details", ""))
	_expanded = expanded and not details.is_empty()
	_apply_content_and_style()
	_reposition_panel()


func is_showing() -> bool:
	return _showing and _panel != null and _panel.visible


func is_expanded() -> bool:
	return _expanded


func is_details_visible() -> bool:
	return _details_label != null and _details_label.visible


func get_displayed_title() -> String:
	return _title_label.text if _title_label != null else ""


func get_displayed_summary() -> String:
	return _summary_label.text if _summary_label != null else ""


func get_displayed_details() -> String:
	return _details_label.text if _details_label != null else ""


func _on_control_mouse_entered(cid: int) -> void:
	if not _bound_providers.has(cid):
		return
	var ctrl_ref: WeakRef = _bound_controls.get(cid, null) as WeakRef
	var ctrl: Control = ctrl_ref.get_ref() as Control if ctrl_ref != null else null
	if ctrl == null or not ctrl.is_visible_in_tree():
		return
	var data: Dictionary = _resolve_provider(_bound_providers[cid])
	if data.is_empty():
		return
	_active_control_id = cid
	var pos: Vector2 = _get_pointer_position(ctrl)
	show_tooltip(data, pos)


func _on_control_mouse_exited(cid: int) -> void:
	if _active_control_id == cid:
		hide_tooltip()


func _on_control_visibility_changed(cid: int) -> void:
	if _active_control_id != cid:
		return
	var ctrl_ref: WeakRef = _bound_controls.get(cid, null) as WeakRef
	var ctrl: Control = ctrl_ref.get_ref() as Control if ctrl_ref != null else null
	if ctrl == null or not ctrl.is_visible_in_tree():
		hide_tooltip()


func _on_control_tree_exiting(cid: int) -> void:
	_bound_providers.erase(cid)
	_bound_controls.erase(cid)
	if _active_control_id == cid:
		hide_tooltip()


func _on_locale_changed(_locale_code: String) -> void:
	if not _showing:
		return
	if _active_control_id != 0 and _bound_providers.has(_active_control_id):
		var data: Dictionary = _resolve_provider(_bound_providers[_active_control_id])
		if data.is_empty():
			hide_tooltip()
			return
		_active_data = data.duplicate(true)
	_apply_content_and_style()
	_reposition_panel()


func _resolve_provider(provider: Variant) -> Dictionary:
	if typeof(provider) == TYPE_CALLABLE:
		var c: Callable = provider as Callable
		if c.is_valid():
			var res: Variant = c.call()
			if typeof(res) == TYPE_DICTIONARY:
				return res as Dictionary
		return {}
	elif typeof(provider) == TYPE_DICTIONARY:
		return provider as Dictionary
	return {}


func _apply_content_and_style() -> void:
	if _panel == null:
		return
	var title: String = str(_active_data.get("title", ""))
	var summary: String = str(_active_data.get("summary", ""))
	var details: String = str(_active_data.get("details", ""))
	var accent_var: Variant = _active_data.get("accent_color", DEFAULT_ACCENT)
	var accent: Color = accent_var as Color if typeof(accent_var) == TYPE_COLOR else DEFAULT_ACCENT

	_title_label.text = title
	_title_label.visible = not title.is_empty()
	_title_label.add_theme_color_override("font_color", accent.lightened(0.15))

	_summary_label.text = summary
	_summary_label.visible = not summary.is_empty()

	var has_details: bool = not details.is_empty()
	var show_details: bool = has_details and _expanded
	_details_sep.visible = show_details
	_details_label.text = details
	_details_label.visible = show_details

	_hint_label.visible = has_details
	if has_details:
		_hint_label.text = _t("tooltip.hint.collapse") if _expanded else _t("tooltip.hint.expand")

	var box := StyleBoxFlat.new()
	box.bg_color = DEFAULT_BG
	box.border_color = accent
	box.border_width_left = 2
	box.border_width_top = 2
	box.border_width_right = 2
	box.border_width_bottom = 2
	box.corner_radius_top_left = 8
	box.corner_radius_top_right = 8
	box.corner_radius_bottom_left = 8
	box.corner_radius_bottom_right = 8
	box.shadow_color = Color(0.0, 0.0, 0.0, 0.45)
	box.shadow_size = 8
	_panel.add_theme_stylebox_override("panel", box)
	_panel.reset_size()


func _reposition_panel() -> void:
	if _panel == null:
		return
	var vp_size := Vector2(1920.0, 1080.0)
	var vp: Viewport = get_viewport()
	if vp != null:
		var vr: Rect2 = vp.get_visible_rect()
		if vr.size.x > 0.0 and vr.size.y > 0.0:
			vp_size = vr.size

	var panel_size: Vector2 = _panel.get_combined_minimum_size()
	var desired := _anchor_pos + CURSOR_OFFSET
	if desired.x + panel_size.x > vp_size.x - VIEWPORT_MARGIN:
		desired.x = _anchor_pos.x - panel_size.x - 14.0
	if desired.y + panel_size.y > vp_size.y - VIEWPORT_MARGIN:
		desired.y = _anchor_pos.y - panel_size.y - 14.0
	desired.x = clampf(desired.x, VIEWPORT_MARGIN, maxf(VIEWPORT_MARGIN, vp_size.x - panel_size.x - VIEWPORT_MARGIN))
	desired.y = clampf(desired.y, VIEWPORT_MARGIN, maxf(VIEWPORT_MARGIN, vp_size.y - panel_size.y - VIEWPORT_MARGIN))
	_panel.position = desired
	_panel.size = panel_size


func _get_pointer_position(ctrl: Control) -> Vector2:
	var vp: Viewport = ctrl.get_viewport()
	if vp != null:
		return vp.get_mouse_position()
	return ctrl.global_position + ctrl.size * 0.5


func _get_loc() -> Node:
	var ml: MainLoop = Engine.get_main_loop()
	if ml is SceneTree:
		return (ml as SceneTree).root.get_node_or_null("Loc")
	return null


func _t(key: String) -> String:
	var loc: Node = _get_loc()
	if loc != null and loc.has_method("t"):
		return str(loc.call("t", key))
	if key == "tooltip.hint.collapse":
		return "Release [Shift] to hide details"
	return "Hold [Shift] for detailed math"
