# res://scripts/ui/options_modal.gd
# Dedicated Options Menu modal consolidating Audio, Voice-Over, Language, Screen Shake,
# Challenge Comics toggle, Tutorial Tips toggle/reset, and contextual Save & Return to Title.
class_name OptionsModal
extends Control

signal closed
signal save_and_title_requested
signal save_imported
signal quit_game_requested

var _tutorial_manager: TutorialManager
var _save_manager: SaveManager
var _show_save_and_title: bool = false
var _ui_initialized: bool = false
var _syncing_ui: bool = false
var _reset_confirmed: bool = false
var _save_transfer_expanded: bool = false

var _title_label: Label
var _audio_header: Label
var _mute_toggle: CheckButton
var _sfx_label: Label
var _sfx_slider: HSlider
var _sfx_value: Label
var _music_label: Label
var _music_slider: HSlider
var _music_value: Label
var _voice_toggle: CheckButton
var _voice_label: Label
var _voice_slider: HSlider
var _voice_value: Label
var _gameplay_header: Label
var _language_label: Label
var _language_option: OptionButton
var _shake_toggle: CheckButton
var _comics_toggle: CheckButton
var _tutorial_toggle: CheckButton
var _reset_tutorials_button: Button
var _reset_confirm_label: Label
var _fullscreen_toggle: CheckButton
var _save_transfer_toggle_button: Button
var _save_transfer_body: VBoxContainer
var _export_save_button: Button
var _import_save_button: Button
var _save_transfer_text_edit: TextEdit
var _save_transfer_status_label: Label
var _save_and_title_button: Button
var _quit_game_button: Button
var _resume_button: Button


func _ready() -> void:
	_ensure_ui_initialized()
	_refresh_labels()
	_sync_from_sources()


func _ensure_ui_initialized() -> void:
	if _ui_initialized:
		return
	var mv: VBoxContainer = $CenterContainer/ModalPanel/ModalMargin/ModalVBox
	_title_label = mv.get_node("HeaderHBox/TitleLabel") as Label

	var av: VBoxContainer = mv.get_node("AudioSection/AudioMargin/AudioVBox") as VBoxContainer
	_audio_header = av.get_node("AudioHeader") as Label
	_mute_toggle = av.get_node("MuteToggle") as CheckButton
	_sfx_label = av.get_node("SfxRow/SfxLabel") as Label
	_sfx_slider = av.get_node("SfxRow/SfxSlider") as HSlider
	_sfx_value = av.get_node("SfxRow/SfxValue") as Label
	_music_label = av.get_node("MusicRow/MusicLabel") as Label
	_music_slider = av.get_node("MusicRow/MusicSlider") as HSlider
	_music_value = av.get_node("MusicRow/MusicValue") as Label
	_voice_toggle = av.get_node("VoiceToggle") as CheckButton
	_voice_label = av.get_node("VoiceRow/VoiceLabel") as Label
	_voice_slider = av.get_node("VoiceRow/VoiceSlider") as HSlider
	_voice_value = av.get_node("VoiceRow/VoiceValue") as Label

	var gv: VBoxContainer = mv.get_node("GameplaySection/GameplayMargin/GameplayVBox") as VBoxContainer
	_gameplay_header = gv.get_node("GameplayHeader") as Label
	_language_label = gv.get_node("LanguageRow/LanguageLabel") as Label
	_language_option = gv.get_node("LanguageRow/LanguageOption") as OptionButton
	_shake_toggle = gv.get_node("ShakeToggle") as CheckButton
	_comics_toggle = gv.get_node("ComicsToggle") as CheckButton
	_tutorial_toggle = gv.get_node("TutorialToggle") as CheckButton
	_reset_tutorials_button = gv.get_node("ResetTutorialRow/ResetTutorialsButton") as Button
	_reset_confirm_label = gv.get_node("ResetTutorialRow/ResetConfirmLabel") as Label

	_save_and_title_button = mv.get_node("FooterHBox/SaveAndTitleButton") as Button
	_resume_button = mv.get_node("FooterHBox/ResumeButton") as Button
	var footer_hbox: HBoxContainer = mv.get_node("FooterHBox") as HBoxContainer

	_fullscreen_toggle = CheckButton.new()
	_fullscreen_toggle.name = "FullscreenToggle"
	gv.add_child(_fullscreen_toggle)
	gv.move_child(_fullscreen_toggle, _shake_toggle.get_index())

	var save_section := PanelContainer.new()
	save_section.name = "SaveTransferSection"
	var sec_style: StyleBox = (mv.get_node("GameplaySection") as PanelContainer).get_theme_stylebox("panel")
	if sec_style != null:
		save_section.add_theme_stylebox_override("panel", sec_style)
	var save_margin := MarginContainer.new()
	save_margin.add_theme_constant_override("margin_left", 16)
	save_margin.add_theme_constant_override("margin_top", 10)
	save_margin.add_theme_constant_override("margin_right", 16)
	save_margin.add_theme_constant_override("margin_bottom", 10)
	save_section.add_child(save_margin)

	var save_vbox := VBoxContainer.new()
	save_vbox.add_theme_constant_override("separation", 8)
	save_margin.add_child(save_vbox)

	_save_transfer_toggle_button = Button.new()
	_save_transfer_toggle_button.name = "SaveTransferToggleButton"
	_save_transfer_toggle_button.custom_minimum_size = Vector2(0, 34)
	_save_transfer_toggle_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	save_vbox.add_child(_save_transfer_toggle_button)

	_save_transfer_body = VBoxContainer.new()
	_save_transfer_body.name = "SaveTransferBody"
	_save_transfer_body.visible = false
	_save_transfer_body.add_theme_constant_override("separation", 8)
	save_vbox.add_child(_save_transfer_body)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 10)
	_export_save_button = Button.new()
	_export_save_button.name = "ExportSaveButton"
	_export_save_button.custom_minimum_size = Vector2(180, 34)
	_import_save_button = Button.new()
	_import_save_button.name = "ImportSaveButton"
	_import_save_button.custom_minimum_size = Vector2(180, 34)
	btn_row.add_child(_export_save_button)
	btn_row.add_child(_import_save_button)
	_save_transfer_body.add_child(btn_row)

	_save_transfer_text_edit = TextEdit.new()
	_save_transfer_text_edit.name = "SaveTransferTextEdit"
	_save_transfer_text_edit.custom_minimum_size = Vector2(0, 110)
	_save_transfer_text_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_save_transfer_body.add_child(_save_transfer_text_edit)

	_save_transfer_status_label = Label.new()
	_save_transfer_status_label.name = "SaveTransferStatusLabel"
	_save_transfer_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_save_transfer_status_label.add_theme_font_size_override("font_size", 13)
	_save_transfer_status_label.visible = false
	_save_transfer_body.add_child(_save_transfer_status_label)

	mv.add_child(save_section)
	mv.move_child(save_section, footer_hbox.get_index())

	_quit_game_button = Button.new()
	_quit_game_button.name = "QuitGameButton"
	_quit_game_button.custom_minimum_size = Vector2(150, 42)
	_quit_game_button.visible = not OS.has_feature("web")
	footer_hbox.add_child(_quit_game_button)
	footer_hbox.move_child(_quit_game_button, 0)

	_mute_toggle.toggled.connect(_on_mute_toggled)
	_sfx_slider.value_changed.connect(_on_sfx_changed)
	_sfx_slider.drag_ended.connect(func(_changed: bool) -> void: _play_sfx("ui_click"))
	_music_slider.value_changed.connect(_on_music_changed)
	_voice_toggle.toggled.connect(_on_voice_toggled)
	_voice_slider.value_changed.connect(_on_voice_changed)
	_voice_slider.drag_ended.connect(func(_changed: bool) -> void: _play_sfx("ui_click"))
	_language_option.item_selected.connect(_on_language_selected)
	_fullscreen_toggle.toggled.connect(_on_fullscreen_toggled)
	_shake_toggle.toggled.connect(_on_shake_toggled)
	_comics_toggle.toggled.connect(_on_comics_toggled)
	_tutorial_toggle.toggled.connect(_on_tutorial_toggled)
	_reset_tutorials_button.pressed.connect(_on_reset_tutorials_pressed)
	_save_transfer_toggle_button.pressed.connect(_on_save_transfer_toggle_pressed)
	_export_save_button.pressed.connect(_on_export_save_pressed)
	_import_save_button.pressed.connect(_on_import_save_pressed)
	_save_and_title_button.pressed.connect(_on_save_and_title_pressed)
	_quit_game_button.pressed.connect(_on_quit_game_pressed)
	_resume_button.pressed.connect(close_options)

	var am: Node = _get_audio()
	if am != null and am.has_signal("settings_changed") and not am.is_connected("settings_changed", _on_settings_changed):
		am.connect("settings_changed", _on_settings_changed)
	var loc: Node = _get_loc()
	if loc != null and loc.has_signal("locale_changed") and not loc.is_connected("locale_changed", _on_locale_changed):
		loc.connect("locale_changed", _on_locale_changed)

	_setup_language_selector()
	_ui_initialized = true


func _exit_tree() -> void:
	var am: Node = _get_audio()
	if am != null and am.has_signal("settings_changed") and am.is_connected("settings_changed", _on_settings_changed):
		am.disconnect("settings_changed", _on_settings_changed)
	var loc: Node = _get_loc()
	if loc != null and loc.has_signal("locale_changed") and loc.is_connected("locale_changed", _on_locale_changed):
		loc.disconnect("locale_changed", _on_locale_changed)


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey:
		var ek: InputEventKey = event as InputEventKey
		if ek.pressed and not ek.echo and ek.keycode == KEY_ESCAPE:
			close_options()
			get_viewport().set_input_as_handled()


func set_save_manager(save_mgr: SaveManager) -> void:
	_save_manager = save_mgr


func open_options(tutorial_mgr: TutorialManager = null, show_save_and_title: bool = false, save_mgr: SaveManager = null) -> void:
	_ensure_ui_initialized()
	_tutorial_manager = tutorial_mgr
	if save_mgr != null:
		_save_manager = save_mgr
	_show_save_and_title = show_save_and_title
	_reset_confirmed = false
	_save_transfer_expanded = false
	_save_transfer_body.visible = false
	_save_transfer_status_label.visible = false
	_save_and_title_button.visible = show_save_and_title
	_quit_game_button.visible = not OS.has_feature("web")
	_reset_confirm_label.visible = false
	visible = true
	_setup_language_selector()
	_refresh_labels()
	_sync_from_sources()


func close_options() -> void:
	if not visible:
		return
	visible = false
	_play_sfx("ui_cancel")
	closed.emit()


func get_language_option() -> OptionButton:
	_ensure_ui_initialized()
	return _language_option


func get_mute_toggle() -> CheckButton:
	_ensure_ui_initialized()
	return _mute_toggle


func get_sfx_slider() -> HSlider:
	_ensure_ui_initialized()
	return _sfx_slider


func get_music_slider() -> HSlider:
	_ensure_ui_initialized()
	return _music_slider


func get_voice_toggle() -> CheckButton:
	_ensure_ui_initialized()
	return _voice_toggle


func get_voice_slider() -> HSlider:
	_ensure_ui_initialized()
	return _voice_slider


func get_shake_toggle() -> CheckButton:
	_ensure_ui_initialized()
	return _shake_toggle


func get_comics_toggle() -> CheckButton:
	_ensure_ui_initialized()
	return _comics_toggle


func get_tutorial_toggle() -> CheckButton:
	_ensure_ui_initialized()
	return _tutorial_toggle


func get_reset_tutorials_button() -> Button:
	_ensure_ui_initialized()
	return _reset_tutorials_button


func get_resume_button() -> Button:
	_ensure_ui_initialized()
	return _resume_button


func get_save_and_title_button() -> Button:
	_ensure_ui_initialized()
	return _save_and_title_button


func get_fullscreen_toggle() -> CheckButton:
	_ensure_ui_initialized()
	return _fullscreen_toggle


func get_save_transfer_toggle_button() -> Button:
	_ensure_ui_initialized()
	return _save_transfer_toggle_button


func get_save_transfer_text_edit() -> TextEdit:
	_ensure_ui_initialized()
	return _save_transfer_text_edit


func get_save_transfer_status_label() -> Label:
	_ensure_ui_initialized()
	return _save_transfer_status_label


func get_export_save_button() -> Button:
	_ensure_ui_initialized()
	return _export_save_button


func get_import_save_button() -> Button:
	_ensure_ui_initialized()
	return _import_save_button


func get_quit_game_button() -> Button:
	_ensure_ui_initialized()
	return _quit_game_button


func _setup_language_selector() -> void:
	_syncing_ui = true
	_language_option.clear()
	var loc: Node = _get_loc()
	if loc != null:
		var locales: Array = loc.get("LOCALES") as Array
		var active_code: String = str(loc.call("get_locale"))
		var sel_idx: int = 0
		for i: int in range(locales.size()):
			var code: String = str(locales[i])
			_language_option.add_item(str(loc.call("get_locale_display_name", code)), i)
			if code == active_code:
				sel_idx = i
		_language_option.select(sel_idx)
	_syncing_ui = false


func _refresh_labels() -> void:
	_title_label.text = _t("options.title")
	_audio_header.text = _t("options.section.audio")
	_mute_toggle.text = _t("options.audio.mute_all")
	_sfx_label.text = _t("options.audio.sfx_volume")
	_music_label.text = _t("options.audio.music_volume")
	_voice_toggle.text = _t("options.audio.voice_enabled")
	_voice_label.text = _t("options.audio.voice_volume")
	_gameplay_header.text = _t("options.section.gameplay")
	_language_label.text = _t("options.gameplay.language")
	_fullscreen_toggle.text = _t("options.gameplay.fullscreen")
	_shake_toggle.text = _t("options.gameplay.screen_shake")
	_comics_toggle.text = _t("options.gameplay.show_comics")
	_tutorial_toggle.text = _t("options.gameplay.tutorials")
	_reset_tutorials_button.text = _t("options.gameplay.reset_tutorials")
	_reset_confirm_label.text = _t("options.gameplay.tutorials_reset_done")
	_reset_confirm_label.visible = _reset_confirmed
	var arrow: String = "▾ " if _save_transfer_expanded else "▸ "
	_save_transfer_toggle_button.text = arrow + _t("options.save.header")
	_export_save_button.text = _t("options.save.export_button")
	_import_save_button.text = _t("options.save.import_button")
	_save_transfer_text_edit.placeholder_text = _t("options.save.placeholder")
	_save_and_title_button.text = _t("options.button.save_and_title")
	_quit_game_button.text = _t("options.button.quit_game")
	_resume_button.text = _t("options.button.resume")


func _sync_from_sources() -> void:
	_syncing_ui = true
	var am: Node = _get_audio()
	if am != null and am.has_method("get_settings"):
		var st: Dictionary = am.call("get_settings") as Dictionary
		_mute_toggle.button_pressed = bool(st.get("muted", false))
		_sfx_slider.value = float(st.get("sfx_volume", 0.85))
		_music_slider.value = float(st.get("music_volume", 0.45))
		_voice_toggle.button_pressed = bool(st.get("voice_enabled", true))
		_voice_slider.value = float(st.get("voice_volume", 0.95))
		_shake_toggle.button_pressed = bool(st.get("screen_shake_enabled", true))
		_comics_toggle.button_pressed = bool(st.get("show_challenge_comics", true))
	_update_slider_labels()
	if DisplayServer.get_name().to_lower() != "headless":
		var mode: DisplayServer.WindowMode = DisplayServer.window_get_mode()
		_fullscreen_toggle.button_pressed = (mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
	if _tutorial_manager != null:
		_tutorial_toggle.button_pressed = _tutorial_manager.is_enabled()
	_syncing_ui = false


func _update_slider_labels() -> void:
	_sfx_value.text = "%d%%" % roundi(_sfx_slider.value * 100.0)
	_music_value.text = "%d%%" % roundi(_music_slider.value * 100.0)
	_voice_value.text = "%d%%" % roundi(_voice_slider.value * 100.0)


func _on_settings_changed(_settings: Dictionary) -> void:
	_sync_from_sources()


func _on_locale_changed(_locale_code: String) -> void:
	_setup_language_selector()
	_refresh_labels()


func _on_mute_toggled(pressed: bool) -> void:
	if _syncing_ui:
		return
	var am: Node = _get_audio()
	if am != null:
		am.call("set_muted", pressed)


func _on_sfx_changed(value: float) -> void:
	_update_slider_labels()
	if _syncing_ui:
		return
	var am: Node = _get_audio()
	if am != null:
		am.call("set_sfx_volume", value)


func _on_music_changed(value: float) -> void:
	_update_slider_labels()
	if _syncing_ui:
		return
	var am: Node = _get_audio()
	if am != null:
		am.call("set_music_volume", value)


func _on_voice_toggled(pressed: bool) -> void:
	if _syncing_ui:
		return
	var am: Node = _get_audio()
	if am != null:
		am.call("set_voice_enabled", pressed)
		_play_sfx("ui_click")


func _on_voice_changed(value: float) -> void:
	_update_slider_labels()
	if _syncing_ui:
		return
	var am: Node = _get_audio()
	if am != null:
		am.call("set_voice_volume", value)


func _on_language_selected(index: int) -> void:
	if _syncing_ui:
		return
	var loc: Node = _get_loc()
	if loc == null:
		return
	var locales: Array = loc.get("LOCALES") as Array
	if index >= 0 and index < locales.size():
		loc.call("set_locale", str(locales[index]))
		_play_sfx("ui_click")


func _on_fullscreen_toggled(pressed: bool) -> void:
	if _syncing_ui:
		return
	if DisplayServer.get_name().to_lower() != "headless":
		DisplayServer.window_set_mode(
			DisplayServer.WINDOW_MODE_FULLSCREEN if pressed else DisplayServer.WINDOW_MODE_WINDOWED
		)
	_play_sfx("ui_click")


func _on_save_transfer_toggle_pressed() -> void:
	_save_transfer_expanded = not _save_transfer_expanded
	_save_transfer_body.visible = _save_transfer_expanded
	_refresh_labels()
	_play_sfx("ui_click")


func _on_export_save_pressed() -> void:
	if _save_manager == null:
		_set_save_status(_t("options.save.error_no_manager"), false)
		return
	var raw_json: String = _save_manager.export_save_bundle_json()
	_save_transfer_text_edit.text = raw_json
	if DisplayServer.get_name().to_lower() != "headless":
		DisplayServer.clipboard_set(raw_json)
	if OS.has_feature("web"):
		JavaScriptBridge.download_buffer(raw_json.to_utf8_buffer(), "star_squad_save.json", "application/json")
		_set_save_status(_t("options.save.exported_web"), true)
	else:
		var backup_path: String = _save_manager.write_desktop_export_backup(raw_json)
		if backup_path.is_empty():
			_set_save_status(_t("options.save.exported_clipboard"), true)
		else:
			_set_save_status(_t_params("options.save.exported_desktop", {"path": backup_path}), true)
	_play_sfx("ui_confirm")


func _on_import_save_pressed() -> void:
	if _save_manager == null:
		_set_save_status(_t("options.save.error_no_manager"), false)
		return
	var res: Dictionary = _save_manager.import_save_bundle_json(_save_transfer_text_edit.text)
	if not bool(res.get("ok", false)):
		_set_save_status(_t_params("options.save.import_error", {"reason": str(res.get("error", "invalid"))}), false)
		_play_sfx("ui_cancel")
		return
	_set_save_status(_t("options.save.import_success"), true)
	_play_sfx("ui_confirm")
	save_imported.emit()


func _set_save_status(msg: String, is_ok: bool) -> void:
	_save_transfer_status_label.text = msg
	_save_transfer_status_label.add_theme_color_override(
		"font_color",
		Color(0.478, 0.898, 0.51, 1) if is_ok else Color(1.0, 0.45, 0.45, 1)
	)
	_save_transfer_status_label.visible = true


func _on_quit_game_pressed() -> void:
	_play_sfx("ui_cancel")
	visible = false
	quit_game_requested.emit()


func _on_shake_toggled(pressed: bool) -> void:
	if _syncing_ui:
		return
	var am: Node = _get_audio()
	if am != null:
		am.call("set_screen_shake_enabled", pressed)
		_play_sfx("ui_click")


func _on_comics_toggled(pressed: bool) -> void:
	if _syncing_ui:
		return
	var am: Node = _get_audio()
	if am != null:
		am.call("set_show_challenge_comics", pressed)
		_play_sfx("ui_click")


func _on_tutorial_toggled(pressed: bool) -> void:
	if _syncing_ui:
		return
	if _tutorial_manager != null:
		_tutorial_manager.set_enabled(pressed)
	_play_sfx("ui_click")


func _on_reset_tutorials_pressed() -> void:
	if _tutorial_manager != null:
		_tutorial_manager.reset_tutorials()
		_syncing_ui = true
		_tutorial_toggle.button_pressed = true
		_syncing_ui = false
	_reset_confirmed = true
	_reset_confirm_label.text = _t("options.gameplay.tutorials_reset_done")
	_reset_confirm_label.visible = true
	_play_sfx("ui_confirm")


func _on_save_and_title_pressed() -> void:
	_play_sfx("ui_confirm")
	visible = false
	save_and_title_requested.emit()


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


func _play_sfx(cue_id: String) -> void:
	var am: Node = _get_audio()
	if am != null and am.has_method("play_sfx"):
		am.call("play_sfx", cue_id)


func _t(key: String) -> String:
	var loc: Node = _get_loc()
	if loc != null and loc.has_method("t"):
		return str(loc.call("t", key))
	return key


func _t_params(key: String, params: Dictionary) -> String:
	var loc: Node = _get_loc()
	if loc != null and loc.has_method("t"):
		return str(loc.call("t", key, params))
	return key
