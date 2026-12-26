# res://scripts/ui/management_nav_bar.gd
# Shared top navigation bar for all management screens (Soldiers, Interceptors,
# Manufacturing, Research, Base Building, Encyclopedia).
class_name ManagementNavBar
extends PanelContainer

signal navigate_requested(screen_id: String)
signal base_changed(base_id: String)
signal help_requested
signal options_requested

const NAV_ITEMS: Array[String] = [
	"soldiers",
	"interceptors",
	"manufacturing",
	"research",
	"buildings",
	"encyclopedia",
]

const COLOR_CARD_BG := Color(0.102, 0.184, 0.294)
const COLOR_ACTIVE_BG := Color(0.082, 0.295, 0.425)
const COLOR_ACCENT_CYAN := Color(0.000, 0.831, 1.000)
const COLOR_ACCENT_GOLD := Color(1.000, 0.820, 0.400)
const NAV_BUTTON_MIN_SIZE := Vector2(132, 36)
const NAV_BUTTON_FONT_SIZE: int = 14
const NAV_BUTTON_PAD_X: float = 14.0
const NAV_BUTTON_PAD_Y: float = 6.0


static func make_nav_button_box(
	bg: Color,
	border: Color,
	border_w: int = 2,
	radius: int = 7,
	pad_x: float = NAV_BUTTON_PAD_X,
	pad_y: float = NAV_BUTTON_PAD_Y,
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


static func apply_nav_button_style(btn: Button, is_active: bool) -> void:
	if btn == null:
		return
	btn.custom_minimum_size = Vector2(maxf(btn.custom_minimum_size.x, NAV_BUTTON_MIN_SIZE.x), NAV_BUTTON_MIN_SIZE.y)
	btn.add_theme_font_size_override("font_size", NAV_BUTTON_FONT_SIZE)
	var bg: Color = COLOR_ACTIVE_BG if is_active else COLOR_CARD_BG
	var bd: Color = COLOR_ACCENT_CYAN if is_active else Color(0.24, 0.38, 0.54, 0.85)
	btn.add_theme_stylebox_override("normal", make_nav_button_box(bg, bd, 2, 7))
	btn.add_theme_stylebox_override("hover", make_nav_button_box(bg.lightened(0.08), COLOR_ACCENT_CYAN, 2, 7))
	btn.add_theme_stylebox_override("pressed", make_nav_button_box(COLOR_ACTIVE_BG, COLOR_ACCENT_GOLD, 2, 7))
	btn.add_theme_stylebox_override("focus", make_nav_button_box(bg, COLOR_ACCENT_CYAN, 2, 7, NAV_BUTTON_PAD_X, NAV_BUTTON_PAD_Y, false))
	btn.add_theme_color_override("font_color", COLOR_ACCENT_CYAN if is_active else Color(0.92, 0.96, 1.0))
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_color_override("font_pressed_color", COLOR_ACCENT_GOLD)


static func get_nav_button_label(state: RunState, screen_id: String, translate_fn: Callable) -> String:
	if state == null:
		return str(translate_fn.call("nav.tab." + screen_id))
	match screen_id:
		"soldiers":
			var wounded: int = 0
			for s: Dictionary in state.soldiers:
				if int(s.get("hp", 0)) < int(s.get("max_hp", 10)) and not bool(s.get("knocked_out_for_run", false)):
					wounded += 1
			if wounded > 0:
				return str(translate_fn.call("geoscape.dock.soldiers_badge", {"count": wounded}))
		"manufacturing":
			var mfg_cnt: int = state.manufacturing_queue.size()
			if mfg_cnt > 0:
				return str(translate_fn.call("geoscape.dock.manufacturing_badge", {"count": mfg_cnt}))
		"research":
			var allocated: int = 0
			for raw_tid: Variant in state.active_research:
				allocated += int((state.active_research[raw_tid] as Dictionary).get("scientists", 0))
			var idle_sci: int = maxi(0, state.scientists - allocated)
			if idle_sci > 0:
				return str(translate_fn.call("geoscape.dock.research_badge", {"count": idle_sci}))
	return str(translate_fn.call("nav.tab." + screen_id))

var _state: RunState
var _active_screen: String = "soldiers"
var _selected_base_id: String = "base_hq"
var _ui_initialized: bool = false
var _nav_buttons: Dictionary = {}

var _globe_button: Button
var _base_option: OptionButton
var _nav_hbox: HBoxContainer
var _resources_hbox: HBoxContainer
var _help_button: Button
var _options_button: Button


func _ready() -> void:
	_ensure_ui_initialized()
	refresh()


func _ensure_ui_initialized() -> void:
	if _ui_initialized:
		return
	_globe_button = $Margin/HBox/LeftHBox/GlobeButton as Button
	_base_option = $Margin/HBox/LeftHBox/BaseOption as OptionButton
	_nav_hbox = $Margin/HBox/NavButtonsHBox as HBoxContainer
	_resources_hbox = $Margin/HBox/RightHBox/ResourcesHBox as HBoxContainer
	_help_button = $Margin/HBox/RightHBox/HelpButton as Button
	_options_button = $Margin/HBox/RightHBox/OptionsButton as Button

	_globe_button.pressed.connect(func() -> void:
		_play_sfx("ui_cancel")
		navigate_requested.emit("globe")
	)
	_base_option.item_selected.connect(_on_base_option_selected)
	_help_button.pressed.connect(func() -> void:
		_play_sfx("ui_click")
		help_requested.emit()
	)
	_options_button.pressed.connect(func() -> void:
		_play_sfx("ui_click")
		options_requested.emit()
	)

	_clear_children(_nav_hbox)
	_nav_buttons.clear()
	for sid: String in NAV_ITEMS:
		var btn := Button.new()
		btn.custom_minimum_size = NAV_BUTTON_MIN_SIZE
		btn.add_theme_font_size_override("font_size", NAV_BUTTON_FONT_SIZE)
		btn.pressed.connect(func() -> void:
			_play_sfx("ui_click")
			navigate_requested.emit(sid)
		)
		_nav_hbox.add_child(btn)
		_nav_buttons[sid] = btn

	var loc: Node = _get_loc()
	if loc != null and loc.has_signal("locale_changed") and not loc.is_connected("locale_changed", _on_locale_changed):
		loc.connect("locale_changed", _on_locale_changed)

	_ui_initialized = true


func _exit_tree() -> void:
	var loc: Node = _get_loc()
	if loc != null and loc.has_signal("locale_changed") and loc.is_connected("locale_changed", _on_locale_changed):
		loc.disconnect("locale_changed", _on_locale_changed)


func setup(run_state: RunState, active_screen: String, selected_base_id: String = "base_hq") -> void:
	_state = run_state
	_active_screen = active_screen
	_selected_base_id = selected_base_id
	_ensure_ui_initialized()
	refresh()


func get_nav_button(screen_id: String) -> Button:
	_ensure_ui_initialized()
	return _nav_buttons.get(screen_id, null) as Button


func refresh() -> void:
	_ensure_ui_initialized()
	_globe_button.text = _t("nav.button.globe")
	_options_button.text = _t("hud.button.options")
	_help_button.tooltip_text = _t("tutorial.button.help_tooltip")

	_style_chrome_button(_globe_button, 154.0, 12.0)
	_style_chrome_button(_help_button, 40.0, 8.0)
	_style_chrome_button(_options_button, 116.0, 12.0)

	var t_call := Callable(self, "_t")
	for sid: String in NAV_ITEMS:
		var btn: Button = _nav_buttons.get(sid, null) as Button
		if btn == null:
			continue
		btn.text = get_nav_button_label(_state, sid, t_call)
		btn.disabled = false
		apply_nav_button_style(btn, sid == _active_screen)

	_refresh_base_switcher()
	_refresh_resources()


func _style_chrome_button(btn: Button, min_w: float, pad_x: float) -> void:
	if btn == null:
		return
	btn.custom_minimum_size = Vector2(min_w, 36.0)
	btn.add_theme_font_size_override("font_size", 13)
	btn.add_theme_stylebox_override("normal", make_nav_button_box(COLOR_CARD_BG, Color(0.24, 0.38, 0.54, 0.85), 2, 7, pad_x, 6.0))
	btn.add_theme_stylebox_override("hover", make_nav_button_box(COLOR_CARD_BG.lightened(0.08), COLOR_ACCENT_CYAN, 2, 7, pad_x, 6.0))
	btn.add_theme_stylebox_override("pressed", make_nav_button_box(COLOR_ACTIVE_BG, COLOR_ACCENT_GOLD, 2, 7, pad_x, 6.0))
	btn.add_theme_stylebox_override("focus", make_nav_button_box(COLOR_CARD_BG, COLOR_ACCENT_CYAN, 2, 7, pad_x, 6.0, false))


func _refresh_base_switcher() -> void:
	if _state == null or _state.bases.size() <= 1:
		_base_option.visible = false
		return
	_base_option.visible = true
	_base_option.clear()
	var sel_idx: int = 0
	for i: int in range(_state.bases.size()):
		var b: Dictionary = _state.bases[i]
		var nk: String = str(b.get("name_key", ""))
		var bname: String = _t(nk, {"num": int(b.get("name_num", 2))}) if not nk.is_empty() else str(b.get("name", ""))
		_base_option.add_item(bname, i)
		if str(b.get("id", "")) == _selected_base_id:
			sel_idx = i
	_base_option.select(sel_idx)


func _refresh_resources() -> void:
	_clear_children(_resources_hbox)
	if _state == null:
		return
	_add_resource_chip("credits", _state.credits)
	for res_id: String in RunState.RESOURCE_IDS:
		_add_resource_chip(res_id, int(_state.resources.get(res_id, 0)))


func _add_resource_chip(res_id: String, amount: int) -> void:
	var hbox := HBoxContainer.new()
	hbox.mouse_filter = Control.MOUSE_FILTER_PASS
	hbox.add_theme_constant_override("separation", 3)
	var tex: Texture2D = AssetLibrary.get_resource_icon(res_id)
	if tex != null:
		var icon := TextureRect.new()
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.custom_minimum_size = Vector2(18, 18)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.texture = tex
		hbox.add_child(icon)
	var lbl := Label.new()
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.text = str(amount)
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", COLOR_ACCENT_GOLD if res_id == "credits" else Color(0.92, 0.96, 1.0))
	hbox.add_child(lbl)

	var tm: Node = _get_tooltip_manager()
	if tm != null and tm.has_method("bind_control"):
		tm.call("bind_control", hbox, func() -> Dictionary:
			var amt: int = _state.credits if res_id == "credits" else int(_state.resources.get(res_id, 0)) if _state != null else 0
			return {
				"title": _t("term.resource." + res_id, {}, "resource"),
				"summary": _t("tooltip.resource.summary", {"amount": amt}),
				"details": _t("tooltip.resource.details." + res_id),
				"accent_color": COLOR_ACCENT_GOLD if res_id == "credits" else COLOR_ACCENT_CYAN,
			}
		)
	_resources_hbox.add_child(hbox)


func _on_base_option_selected(index: int) -> void:
	if _state == null or index < 0 or index >= _state.bases.size():
		return
	_selected_base_id = str(_state.bases[index]["id"])
	_play_sfx("ui_click")
	base_changed.emit(_selected_base_id)


func _on_locale_changed(_locale_code: String) -> void:
	refresh()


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
