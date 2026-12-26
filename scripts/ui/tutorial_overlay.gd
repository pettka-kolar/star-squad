# res://scripts/ui/tutorial_overlay.gd
# FullHD kid-friendly contextual tutorial overlay with optional pulsing cyan spotlight cutout.
# Blocks clicks behind itself while active, supports Enter/Space/Escape, and updates live on locale change.
class_name TutorialOverlay
extends Control

signal overlay_closed
signal skip_all_requested

const DIM_COLOR := Color(0.02, 0.043, 0.078, 0.58) # #050B14 @ ~58%
const SPOTLIGHT_COLOR := Color(0.000, 0.831, 1.000, 0.95) # #00D4FF
const SPOTLIGHT_PAD: float = 8.0

var _steps: Array[Dictionary] = []
var _step_index: int = 0
var _tutorial_mgr: TutorialManager = null
var _spotlight_resolver: Callable = Callable()
var _active_spotlight_rect := Rect2()
var _has_spotlight: bool = false
var _pulse_time: float = 0.0
var _ui_initialized: bool = false

var _card_panel: PanelContainer
var _portrait: TextureRect
var _speaker_label: Label
var _speaking_badge: Label
var _title_label: Label
var _step_counter_label: Label
var _body_label: Label
var _skip_button: Button
var _replay_voice_button: Button
var _back_button: Button
var _next_button: Button


func _ready() -> void:
	_ensure_ui_initialized()


func _ensure_ui_initialized() -> void:
	if _ui_initialized:
		return
	mouse_filter = Control.MOUSE_FILTER_STOP
	_card_panel = $CardPanel
	_portrait = $CardPanel/CardVBox/BodyHBox/SpeakerVBox/Portrait
	_speaker_label = $CardPanel/CardVBox/BodyHBox/SpeakerVBox/SpeakerLabel
	_speaking_badge = $CardPanel/CardVBox/BodyHBox/SpeakerVBox/SpeakingBadge
	_title_label = $CardPanel/CardVBox/BodyHBox/TextVBox/TopRow/TitleLabel
	_step_counter_label = $CardPanel/CardVBox/BodyHBox/TextVBox/TopRow/StepCounterLabel
	_body_label = $CardPanel/CardVBox/BodyHBox/TextVBox/BodyLabel
	_skip_button = $CardPanel/CardVBox/FooterHBox/SkipButton
	_replay_voice_button = $CardPanel/CardVBox/FooterHBox/ReplayVoiceButton
	_back_button = $CardPanel/CardVBox/FooterHBox/BackButton
	_next_button = $CardPanel/CardVBox/FooterHBox/NextButton

	_skip_button.pressed.connect(_on_skip_all_pressed)
	_replay_voice_button.pressed.connect(_on_replay_voice_pressed)
	_back_button.pressed.connect(_on_back_pressed)
	_next_button.pressed.connect(_on_next_pressed)

	var am: Node = _get_audio()
	if am != null:
		if am.has_signal("voice_started") and not am.is_connected("voice_started", _on_voice_started):
			am.connect("voice_started", _on_voice_started)
		if am.has_signal("voice_finished") and not am.is_connected("voice_finished", _on_voice_finished):
			am.connect("voice_finished", _on_voice_finished)
		if am.has_signal("settings_changed") and not am.is_connected("settings_changed", _on_audio_settings_changed):
			am.connect("settings_changed", _on_audio_settings_changed)

	var loc: Node = _get_loc()
	if loc != null and loc.has_signal("locale_changed") and not loc.is_connected("locale_changed", _on_locale_changed):
		loc.connect("locale_changed", _on_locale_changed)

	_ui_initialized = true


func _exit_tree() -> void:
	_stop_voice()
	var loc: Node = _get_loc()
	if loc != null and loc.has_signal("locale_changed") and loc.is_connected("locale_changed", _on_locale_changed):
		loc.disconnect("locale_changed", _on_locale_changed)
	var am: Node = _get_audio()
	if am != null:
		if am.has_signal("voice_started") and am.is_connected("voice_started", _on_voice_started):
			am.disconnect("voice_started", _on_voice_started)
		if am.has_signal("voice_finished") and am.is_connected("voice_finished", _on_voice_finished):
			am.disconnect("voice_finished", _on_voice_finished)
		if am.has_signal("settings_changed") and am.is_connected("settings_changed", _on_audio_settings_changed):
			am.disconnect("settings_changed", _on_audio_settings_changed)
	_has_spotlight = false


func _process(delta: float) -> void:
	if not visible:
		return
	if _has_spotlight:
		_pulse_time += delta
		queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey:
		var ek: InputEventKey = event as InputEventKey
		if ek.pressed and not ek.echo:
			if ek.keycode == KEY_ENTER or ek.keycode == KEY_KP_ENTER or ek.keycode == KEY_SPACE:
				_on_next_pressed()
				get_viewport().set_input_as_handled()
			elif ek.keycode == KEY_ESCAPE:
				dismiss()
				get_viewport().set_input_as_handled()


func _draw() -> void:
	if not visible:
		return
	var full := Rect2(Vector2.ZERO, size)
	if full.size.x <= 1.0 or full.size.y <= 1.0:
		full = Rect2(Vector2.ZERO, Vector2(1920.0, 1080.0))

	if not _has_spotlight:
		draw_rect(full, DIM_COLOR, true)
		return

	# Punch 4-rect dimmed backdrop cutout around the spotlight target
	var sr: Rect2 = _active_spotlight_rect.intersection(full)
	if sr.size.x <= 4.0 or sr.size.y <= 4.0:
		draw_rect(full, DIM_COLOR, true)
		return

	# Top strip
	draw_rect(Rect2(0.0, 0.0, full.size.x, sr.position.y), DIM_COLOR, true)
	# Bottom strip
	draw_rect(Rect2(0.0, sr.end.y, full.size.x, maxf(0.0, full.size.y - sr.end.y)), DIM_COLOR, true)
	# Left strip
	draw_rect(Rect2(0.0, sr.position.y, sr.position.x, sr.size.y), DIM_COLOR, true)
	# Right strip
	draw_rect(Rect2(sr.end.x, sr.position.y, maxf(0.0, full.size.x - sr.end.x), sr.size.y), DIM_COLOR, true)

	# Animated cyan highlight frame
	var pulse: float = 0.68 + 0.32 * sin(_pulse_time * 4.5)
	var rim_col := Color(SPOTLIGHT_COLOR.r, SPOTLIGHT_COLOR.g, SPOTLIGHT_COLOR.b, pulse)
	draw_rect(sr, rim_col, false, 4.0)
	draw_rect(sr.grow(3.0), Color(SPOTLIGHT_COLOR.r, SPOTLIGHT_COLOR.g, SPOTLIGHT_COLOR.b, pulse * 0.35), false, 3.0)


func show_steps(
	steps: Array,
	tutorial_mgr: TutorialManager,
	spotlight_resolver: Callable = Callable()
) -> void:
	_ensure_ui_initialized()
	_steps.clear()
	for raw: Variant in steps:
		if typeof(raw) == TYPE_DICTIONARY:
			_steps.append((raw as Dictionary).duplicate(true))
	if _steps.is_empty():
		return

	_hide_active_tooltip()
	_tutorial_mgr = tutorial_mgr
	_spotlight_resolver = spotlight_resolver
	_step_index = 0
	_pulse_time = 0.0
	visible = true
	_render_current_step()
	call_deferred("_position_card")


func _hide_active_tooltip() -> void:
	var ml: MainLoop = Engine.get_main_loop()
	if ml is SceneTree:
		var tm: Node = (ml as SceneTree).root.get_node_or_null("TooltipManager")
		if tm != null and tm.has_method("hide_tooltip"):
			tm.call("hide_tooltip")


func dismiss() -> void:
	if not visible:
		return
	_stop_voice()
	visible = false
	_has_spotlight = false
	_speaking_badge.visible = false
	_steps.clear()
	queue_redraw()
	overlay_closed.emit()


func get_title_text() -> String:
	_ensure_ui_initialized()
	return _title_label.text


func get_body_text() -> String:
	_ensure_ui_initialized()
	return _body_label.text


func get_next_button() -> Button:
	_ensure_ui_initialized()
	return _next_button


func get_back_button() -> Button:
	_ensure_ui_initialized()
	return _back_button


func get_skip_button() -> Button:
	_ensure_ui_initialized()
	return _skip_button


func get_replay_voice_button() -> Button:
	_ensure_ui_initialized()
	return _replay_voice_button


func is_speaking_badge_visible() -> bool:
	_ensure_ui_initialized()
	return _speaking_badge.visible


func _render_current_step() -> void:
	if _step_index < 0 or _step_index >= _steps.size():
		return
	var step: Dictionary = _steps[_step_index]
	var speaker_id: String = str(step.get("speaker_id", "vega"))
	var portrait_tex: Texture2D = _get_speaker_portrait(speaker_id)
	_portrait.texture = portrait_tex
	_portrait.visible = (portrait_tex != null)

	_speaker_label.text = _t(str(step.get("speaker_role_key", "tutorial.speaker.vega")))
	_title_label.text = _t(str(step.get("title_key", "")))
	_body_label.text = _t(str(step.get("body_key", "")))
	_step_counter_label.text = _t("tutorial.step_counter", {
		"current": _step_index + 1,
		"total": _steps.size(),
	})

	_skip_button.text = _t("tutorial.button.skip_all")
	_replay_voice_button.text = _t("tutorial.button.replay_voice")
	_speaking_badge.text = _t("tutorial.badge.speaking")
	_refresh_voice_button_state()
	_back_button.text = _t("tutorial.button.back")
	_back_button.disabled = (_step_index == 0)

	var is_last: bool = (_step_index >= _steps.size() - 1)
	_next_button.text = _t("tutorial.button.got_it") if is_last else _t("tutorial.button.next")

	_update_spotlight(str(step.get("spotlight_target_id", "")))
	_position_card()
	queue_redraw()
	if visible:
		_play_voice(str(step.get("id", "")))


func _update_spotlight(target_id: String) -> void:
	_has_spotlight = false
	if target_id.is_empty() or not _spotlight_resolver.is_valid():
		return
	var target_var: Variant = _spotlight_resolver.call(target_id)
	if not (target_var is Control):
		return
	var target: Control = target_var as Control
	if not is_instance_valid(target) or not target.is_visible_in_tree():
		return
	var g_rect: Rect2 = target.get_global_rect()
	if g_rect.size.x < 16.0 or g_rect.size.y < 16.0:
		return
	var vp_size: Vector2 = size
	if vp_size.x <= 1.0 or vp_size.y <= 1.0:
		vp_size = Vector2(1920.0, 1080.0)
	var vp_rect := Rect2(Vector2.ZERO, vp_size)
	var raw_rect := Rect2(g_rect.position - global_position, g_rect.size).grow(SPOTLIGHT_PAD)
	var clamped: Rect2 = raw_rect.intersection(vp_rect)
	if clamped.size.x < 16.0 or clamped.size.y < 16.0:
		return
	_active_spotlight_rect = clamped
	_has_spotlight = true


func _position_card() -> void:
	if _card_panel == null:
		return
	var vp_size: Vector2 = size
	if vp_size.x < 200.0 or vp_size.y < 200.0:
		vp_size = Vector2(1920.0, 1080.0)

	var card_size: Vector2 = _card_panel.get_combined_minimum_size()
	card_size.x = maxf(card_size.x, 720.0)
	card_size.y = maxf(card_size.y, 220.0)

	var margin: float = 28.0
	var desired := (vp_size - card_size) * 0.5

	if _has_spotlight:
		var sr: Rect2 = _active_spotlight_rect
		var space_below: float = vp_size.y - sr.end.y
		var space_above: float = sr.position.y
		var space_right: float = vp_size.x - sr.end.x
		var space_left: float = sr.position.x

		if space_below >= card_size.y + margin * 2.0:
			desired = Vector2(sr.get_center().x - card_size.x * 0.5, sr.end.y + margin)
		elif space_above >= card_size.y + margin * 2.0:
			desired = Vector2(sr.get_center().x - card_size.x * 0.5, sr.position.y - card_size.y - margin)
		elif space_right >= card_size.x + margin * 2.0:
			desired = Vector2(sr.end.x + margin, sr.get_center().y - card_size.y * 0.5)
		elif space_left >= card_size.x + margin * 2.0:
			desired = Vector2(sr.position.x - card_size.x - margin, sr.get_center().y - card_size.y * 0.5)

	desired.x = clampf(desired.x, margin, maxf(margin, vp_size.x - card_size.x - margin))
	desired.y = clampf(desired.y, margin, maxf(margin, vp_size.y - card_size.y - margin))
	_card_panel.position = desired


func _get_speaker_portrait(speaker_id: String) -> Texture2D:
	match speaker_id:
		"pilot_vega", "vega":
			return AssetLibrary.get_pilot_portrait("vega")
		"buzz":
			return AssetLibrary.get_pilot_portrait("buzz")
		"assault_rex", "rex":
			return AssetLibrary.get_role_portrait("assault")
		"sniper_nova", "nova":
			return AssetLibrary.get_role_portrait("sniper")
		"tech_pip", "pip":
			return AssetLibrary.get_role_portrait("tech")
		_:
			return AssetLibrary.get_role_portrait("envoy")


func _on_back_pressed() -> void:
	if _step_index > 0:
		_play_sfx("ui_click")
		_step_index -= 1
		_render_current_step()


func _on_next_pressed() -> void:
	if _step_index < 0 or _step_index >= _steps.size():
		dismiss()
		return
	var cur_id: String = str(_steps[_step_index].get("id", ""))
	if _tutorial_mgr != null and not cur_id.is_empty():
		_tutorial_mgr.mark_step_seen(cur_id)

	if _step_index >= _steps.size() - 1:
		_play_sfx("ui_confirm")
		dismiss()
	else:
		_play_sfx("ui_click")
		_step_index += 1
		_render_current_step()


func _on_skip_all_pressed() -> void:
	_play_sfx("ui_cancel")
	if _tutorial_mgr != null:
		_tutorial_mgr.skip_all_tutorials()
	skip_all_requested.emit()
	dismiss()


func _on_locale_changed(_locale_code: String) -> void:
	if visible and not _steps.is_empty():
		_render_current_step()


func _get_loc() -> Node:
	var ml: MainLoop = Engine.get_main_loop()
	if ml is SceneTree:
		return (ml as SceneTree).root.get_node_or_null("Loc")
	return null


func _t(key: String, params: Dictionary = {}, ctx: String = "") -> String:
	var loc: Node = _get_loc()
	if loc != null and loc.has_method("t"):
		return str(loc.call("t", key, params, ctx))
	return key


func _on_replay_voice_pressed() -> void:
	if _step_index >= 0 and _step_index < _steps.size():
		_play_voice(str(_steps[_step_index].get("id", "")))


func _on_voice_started(_cue_id: String, _locale_code: String) -> void:
	if _speaking_badge != null and visible:
		_speaking_badge.visible = true


func _on_voice_finished(_cue_id: String) -> void:
	if _speaking_badge != null:
		_speaking_badge.visible = false


func _on_audio_settings_changed(_settings: Dictionary) -> void:
	_refresh_voice_button_state()


func _refresh_voice_button_state() -> void:
	if _replay_voice_button == null:
		return
	var am: Node = _get_audio()
	var can_play: bool = true
	if am != null and am.has_method("get_settings"):
		var st: Dictionary = am.call("get_settings") as Dictionary
		can_play = bool(st.get("voice_enabled", true)) and not bool(st.get("muted", false))
	_replay_voice_button.disabled = not can_play


func _get_audio() -> Node:
	var ml: MainLoop = Engine.get_main_loop()
	if ml is SceneTree:
		return (ml as SceneTree).root.get_node_or_null("AudioManager")
	return null


func _play_voice(step_id: String) -> void:
	if step_id.is_empty():
		return
	var am: Node = _get_audio()
	if am != null and am.has_method("play_voice"):
		am.call("play_voice", step_id)


func _stop_voice() -> void:
	var am: Node = _get_audio()
	if am != null and am.has_method("stop_voice"):
		am.call("stop_voice")


func _play_sfx(cue_id: String) -> void:
	var am: Node = _get_audio()
	if am != null and am.has_method("play_sfx"):
		am.call("play_sfx", cue_id)
