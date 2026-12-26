# res://scripts/ui/audio_controls_bar.gd
# Compact, reusable Audio & Screen-Shake Controls Bar synced bidirectionally with AudioManager.
class_name AudioControlsBar
extends HBoxContainer

var _ui_initialized: bool = false
var _syncing_ui: bool = false

var _mute_button: Button
var _sfx_label: Label
var _sfx_slider: HSlider
var _music_label: Label
var _music_slider: HSlider
var _voice_label: Label
var _voice_slider: HSlider
var _voice_toggle: CheckButton
var _shake_toggle: CheckButton
var _comics_toggle: CheckButton


func _ready() -> void:
	_ensure_ui_initialized()
	_refresh_labels()
	_sync_from_audio_manager()


func _ensure_ui_initialized() -> void:
	if _ui_initialized:
		return
	_mute_button = $MuteButton
	_sfx_label = $SfxLabel
	_sfx_slider = $SfxSlider
	_music_label = $MusicLabel
	_music_slider = $MusicSlider
	_voice_label = Label.new()
	_voice_label.add_theme_font_size_override("font_size", 12)
	add_child(_voice_label)
	_voice_slider = HSlider.new()
	_voice_slider.custom_minimum_size = Vector2(72, 20)
	_voice_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_voice_slider.max_value = 1.0
	_voice_slider.step = 0.05
	_voice_slider.value = 0.95
	add_child(_voice_slider)
	_voice_toggle = CheckButton.new()
	_voice_toggle.name = "VoiceToggle"
	_voice_toggle.add_theme_font_size_override("font_size", 12)
	add_child(_voice_toggle)
	_shake_toggle = $ShakeToggle
	_comics_toggle = CheckButton.new()
	_comics_toggle.name = "ComicsToggle"
	_comics_toggle.add_theme_font_size_override("font_size", 12)
	add_child(_comics_toggle)

	_mute_button.pressed.connect(_on_mute_pressed)
	_sfx_slider.value_changed.connect(_on_sfx_slider_changed)
	_music_slider.value_changed.connect(_on_music_slider_changed)
	_voice_slider.value_changed.connect(_on_voice_slider_changed)
	_voice_toggle.toggled.connect(_on_voice_toggled)
	_shake_toggle.toggled.connect(_on_shake_toggled)
	_comics_toggle.toggled.connect(_on_comics_toggled)

	var am: Node = _get_audio()
	if am != null and am.has_signal("settings_changed") and not am.is_connected("settings_changed", _on_settings_changed):
		am.connect("settings_changed", _on_settings_changed)

	var loc: Node = _get_loc()
	if loc != null and loc.has_signal("locale_changed") and not loc.is_connected("locale_changed", _on_locale_changed):
		loc.connect("locale_changed", _on_locale_changed)

	_ui_initialized = true


func _exit_tree() -> void:
	var am: Node = _get_audio()
	if am != null and am.has_signal("settings_changed") and am.is_connected("settings_changed", _on_settings_changed):
		am.disconnect("settings_changed", _on_settings_changed)

	var loc: Node = _get_loc()
	if loc != null and loc.has_signal("locale_changed") and loc.is_connected("locale_changed", _on_locale_changed):
		loc.disconnect("locale_changed", _on_locale_changed)


func _refresh_labels() -> void:
	var am: Node = _get_audio()
	var is_muted: bool = false
	if am != null:
		is_muted = bool((am.call("get_settings") as Dictionary).get("muted", false))
	_mute_button.text = _t("audio.muted") if is_muted else _t("audio.sound_on")
	_sfx_label.text = _t("audio.sfx")
	_music_label.text = _t("audio.music")
	if _voice_label != null:
		_voice_label.text = _t("audio.voice")
	if _voice_toggle != null:
		_voice_toggle.text = _t("audio.voice_toggle")
	_shake_toggle.text = _t("audio.screen_shake")
	if _comics_toggle != null:
		_comics_toggle.text = _t("audio.show_comics")


func _sync_from_audio_manager() -> void:
	var am: Node = _get_audio()
	if am == null:
		return
	var st: Dictionary = am.call("get_settings") as Dictionary
	_syncing_ui = true
	_sfx_slider.value = float(st.get("sfx_volume", 0.85))
	_music_slider.value = float(st.get("music_volume", 0.45))
	if _voice_slider != null:
		_voice_slider.value = float(st.get("voice_volume", 0.95))
	if _voice_toggle != null:
		_voice_toggle.button_pressed = bool(st.get("voice_enabled", true))
	_shake_toggle.button_pressed = bool(st.get("screen_shake_enabled", true))
	if _comics_toggle != null:
		_comics_toggle.button_pressed = bool(st.get("show_challenge_comics", true))
	_syncing_ui = false
	_refresh_labels()


func _on_settings_changed(_settings: Dictionary) -> void:
	_sync_from_audio_manager()


func _on_locale_changed(_locale_code: String) -> void:
	_refresh_labels()


func _on_mute_pressed() -> void:
	var am: Node = _get_audio()
	if am == null:
		return
	var cur: bool = bool((am.call("get_settings") as Dictionary).get("muted", false))
	am.call("set_muted", not cur)
	if cur:
		am.call("play_sfx", "ui_click")


func _on_sfx_slider_changed(value: float) -> void:
	if _syncing_ui:
		return
	var am: Node = _get_audio()
	if am != null:
		am.call("set_sfx_volume", value)


func _on_music_slider_changed(value: float) -> void:
	if _syncing_ui:
		return
	var am: Node = _get_audio()
	if am != null:
		am.call("set_music_volume", value)


func _on_voice_slider_changed(value: float) -> void:
	if _syncing_ui:
		return
	var am: Node = _get_audio()
	if am != null:
		am.call("set_voice_volume", value)


func _on_voice_toggled(pressed: bool) -> void:
	if _syncing_ui:
		return
	var am: Node = _get_audio()
	if am != null:
		am.call("set_voice_enabled", pressed)
		am.call("play_sfx", "ui_click")


func _on_shake_toggled(pressed: bool) -> void:
	if _syncing_ui:
		return
	var am: Node = _get_audio()
	if am != null:
		am.call("set_screen_shake_enabled", pressed)
		am.call("play_sfx", "ui_click")


func _on_comics_toggled(pressed: bool) -> void:
	if _syncing_ui:
		return
	var am: Node = _get_audio()
	if am != null:
		am.call("set_show_challenge_comics", pressed)
		am.call("play_sfx", "ui_click")


func _get_audio() -> Node:
	var ml: MainLoop = Engine.get_main_loop()
	if ml is SceneTree:
		return (ml as SceneTree).root.get_node_or_null("AudioManager")
	return null


func _get_loc() -> Node:
	var ml: MainLoop = Engine.get_main_loop()
	if ml is SceneTree:
		return (ml as SceneTree).root.get_node_or_null("Loc")
	return null


func _t(key: String) -> String:
	var loc: Node = _get_loc()
	if loc != null:
		return str(loc.call("t", key))
	return key
