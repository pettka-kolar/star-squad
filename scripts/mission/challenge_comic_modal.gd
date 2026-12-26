# res://scripts/mission/challenge_comic_modal.gd
# FullHD 4-Panel Comic Strip & Situation Briefing Modal (GDD v1.2 / v1.4).
# Supports dual modes:
#   - "result": 4-panel progressive reveal, angled SFX burst, gendered caption, pills, and VO
#   - "situation": expandable tile situation comic briefing with fail damage & counter weak points (no VO)
class_name ChallengeComicModal
extends Control

signal comic_dismissed
signal skip_comics_toggled(skip: bool)

const ACCENT_COLORS: Dictionary = {
	"success": Color(0.478, 0.898, 0.510),
	"fail": Color(0.902, 0.224, 0.275),
	"objective": Color(1.000, 0.820, 0.400),
	"ko": Color(0.000, 0.831, 1.000),
}

const FALLBACK_BG_COLORS: Dictionary = {
	"success": Color(0.08, 0.26, 0.22),
	"fail": Color(0.28, 0.10, 0.14),
	"objective": Color(0.18, 0.16, 0.34),
	"ko": Color(0.08, 0.20, 0.36),
}

var _descriptor: Dictionary = {}
var _soldier: Dictionary = {}
var _challenge: Dictionary = {}
var _fighter: Dictionary = {}
var _outcome: Dictionary = {}
var _comic_mode: String = "result" # "result" | "situation" | "interception"
var _four_panel_active: bool = false
var _revealed_panels: int = 4
var _panel_slots: Array[PanelContainer] = []
var _panel_textures: Array[TextureRect] = []

var _active_tween: Tween
var _reveal_tween: Tween
var _syncing_skip: bool = false
var _ui_initialized: bool = false

var _backdrop: ColorRect
var _card: PanelContainer
var _soldier_badge: PanelContainer
var _soldier_portrait: TextureRect
var _soldier_label: Label
var _situation_badge: PanelContainer
var _situation_icon: TextureRect
var _situation_kicker: Label
var _situation_title: Label
var _burst_panel: PanelContainer
var _burst_label: Label
var _artwork_frame: Control
var _artwork_bg: ColorRect
var _four_panel_grid: GridContainer
var _artwork_rect: TextureRect
var _fallback_portrait: TextureRect
var _caption_label: Label
var _detail_label: Label
var _pills_hbox: Container
var _continue_button: Button
var _replay_voice_button: Button
var _skip_checkbox: CheckBox


func _ready() -> void:
	_ensure_ui_initialized()
	if not _descriptor.is_empty():
		_render()


func _ensure_ui_initialized() -> void:
	if _ui_initialized:
		return
	_backdrop = $Backdrop
	_card = $Center/ComicCard
	var cv: VBoxContainer = $Center/ComicCard/CardVBox
	var hh: HBoxContainer = cv.get_node("HeaderHBox") as HBoxContainer
	_soldier_badge = hh.get_node("SoldierBadge") as PanelContainer
	_soldier_portrait = hh.get_node("SoldierBadge/SoldierMargin/SoldierHBox/SoldierPortrait") as TextureRect
	_soldier_label = hh.get_node("SoldierBadge/SoldierMargin/SoldierHBox/SoldierLabel") as Label
	_situation_badge = hh.get_node("SituationBadge") as PanelContainer
	_situation_icon = hh.get_node("SituationBadge/SitMargin/SitHBox/SituationIcon") as TextureRect
	_situation_kicker = hh.get_node("SituationBadge/SitMargin/SitHBox/SitMetaVBox/SituationKicker") as Label
	_situation_title = hh.get_node("SituationBadge/SitMargin/SitHBox/SitMetaVBox/SituationTitle") as Label
	_burst_panel = hh.get_node("BurstPanel") as PanelContainer
	_burst_label = hh.get_node("BurstPanel/BurstMargin/BurstLabel") as Label

	_artwork_frame = cv.get_node("ArtworkFrame") as Control
	_artwork_bg = _artwork_frame.get_node("ArtworkBg") as ColorRect
	_four_panel_grid = _artwork_frame.get_node("FourPanelGrid") as GridContainer
	_artwork_rect = _artwork_frame.get_node("ArtworkTexture") as TextureRect
	_fallback_portrait = _artwork_frame.get_node("FallbackPortrait") as TextureRect

	_caption_label = cv.get_node("CaptionBox/CaptionMargin/CaptionVBox/CaptionLabel") as Label
	_detail_label = cv.get_node("CaptionBox/CaptionMargin/CaptionVBox/DetailLabel") as Label
	_pills_hbox = cv.get_node("CaptionBox/CaptionMargin/CaptionVBox/PillsHBox") as Container
	_continue_button = cv.get_node("FooterHBox/ContinueButton") as Button
	_replay_voice_button = cv.get_node("FooterHBox/ReplayVoiceButton") as Button
	_skip_checkbox = cv.get_node("FooterHBox/SkipCheckbox") as CheckBox

	_build_four_panel_slots()

	UiButtonStyler.style_button(
		_continue_button,
		Color(0.10, 0.34, 0.56), Color(0.0, 0.831, 1.0),
		Color(0.14, 0.44, 0.68), Color(0.55, 0.94, 1.0),
		Color(0.08, 0.26, 0.44), Color(1.0, 0.82, 0.40),
		2, 8, 16.0, 8.0
	)
	UiButtonStyler.style_button(
		_replay_voice_button,
		Color(0.14, 0.24, 0.38), Color(0.32, 0.64, 0.86),
		Color(0.18, 0.32, 0.48), Color(0.0, 0.831, 1.0),
		Color(0.10, 0.18, 0.30), Color(1.0, 0.82, 0.40),
		2, 8, 12.0, 8.0
	)

	_backdrop.gui_input.connect(_on_surface_gui_input)
	_card.gui_input.connect(_on_surface_gui_input)
	_continue_button.pressed.connect(dismiss)
	_replay_voice_button.pressed.connect(_on_replay_voice_pressed)
	_skip_checkbox.toggled.connect(_on_skip_toggled)

	var am: Node = _get_audio()
	if am != null and am.has_signal("settings_changed") and not am.is_connected("settings_changed", _on_audio_settings_changed):
		am.connect("settings_changed", _on_audio_settings_changed)

	var loc: Node = _get_loc()
	if loc != null and loc.has_signal("locale_changed") and not loc.is_connected("locale_changed", _on_locale_changed):
		loc.connect("locale_changed", _on_locale_changed)

	_ui_initialized = true


func _build_four_panel_slots() -> void:
	_clear_children(_four_panel_grid)
	_panel_slots.clear()
	_panel_textures.clear()
	for i: int in range(4):
		var frame := PanelContainer.new()
		frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
		frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
		frame.add_theme_stylebox_override("panel", _make_box(Color(0.063, 0.098, 0.157), Color(0.063, 0.098, 0.157), 4, 4))

		var holder := Control.new()
		holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
		holder.clip_contents = true
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE

		var tex_rect := TextureRect.new()
		tex_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(tex_rect)

		var num_badge := PanelContainer.new()
		num_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		num_badge.position = Vector2(6, 6)
		num_badge.add_theme_stylebox_override("panel", _make_box(Color(0.063, 0.098, 0.157, 0.90), Color(0.0, 0.831, 1.0), 2, 10))
		var nm := MarginContainer.new()
		nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
		nm.add_theme_constant_override("margin_left", 7)
		nm.add_theme_constant_override("margin_right", 7)
		nm.add_theme_constant_override("margin_top", 1)
		nm.add_theme_constant_override("margin_bottom", 1)
		var nl := Label.new()
		nl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		nl.text = str(i + 1)
		nl.add_theme_font_size_override("font_size", 13)
		nl.add_theme_color_override("font_color", Color(1.0, 0.92, 0.55))
		nm.add_child(nl)
		num_badge.add_child(nm)
		holder.add_child(num_badge)

		frame.add_child(holder)
		_four_panel_grid.add_child(frame)
		_panel_slots.append(frame)
		_panel_textures.append(tex_rect)


func _exit_tree() -> void:
	_stop_vo()
	_kill_tweens()
	var am: Node = _get_audio()
	if am != null and am.has_signal("settings_changed") and am.is_connected("settings_changed", _on_audio_settings_changed):
		am.disconnect("settings_changed", _on_audio_settings_changed)
	var loc: Node = _get_loc()
	if loc != null and loc.has_signal("locale_changed") and loc.is_connected("locale_changed", _on_locale_changed):
		loc.disconnect("locale_changed", _on_locale_changed)


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey:
		var ek: InputEventKey = event as InputEventKey
		if not ek.pressed or ek.echo:
			return
		if ek.keycode == KEY_ESCAPE:
			dismiss()
			get_viewport().set_input_as_handled()
		elif ek.keycode in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]:
			advance_or_dismiss()
			get_viewport().set_input_as_handled()


func present(
	descriptor: Dictionary,
	soldier: Dictionary,
	challenge: Dictionary,
	outcome: Dictionary,
	skip_checked: bool = false
) -> void:
	_comic_mode = "result"
	_descriptor = descriptor.duplicate(true)
	_soldier = soldier.duplicate(true)
	_challenge = challenge.duplicate(true)
	_outcome = outcome.duplicate(true)
	_ensure_ui_initialized()
	_syncing_skip = true
	_skip_checkbox.button_pressed = skip_checked
	_syncing_skip = false
	visible = true
	_render()
	_start_panel_reveal()
	_play_pop_in()
	_play_vo()


func present_interception(
	descriptor: Dictionary,
	pilot: Dictionary,
	fighter: Dictionary,
	ufo: Dictionary,
	outcome: Dictionary,
	skip_checked: bool = false
) -> void:
	_comic_mode = "interception"
	_descriptor = descriptor.duplicate(true)
	_soldier = pilot.duplicate(true)
	_fighter = fighter.duplicate(true)
	_challenge = ufo.duplicate(true)
	_outcome = outcome.duplicate(true)
	_ensure_ui_initialized()
	_syncing_skip = true
	_skip_checkbox.button_pressed = skip_checked
	_syncing_skip = false
	visible = true
	_render()
	_start_panel_reveal()
	_play_pop_in()
	_play_vo()


func present_situation(situation_data: Dictionary) -> void:
	_stop_vo()
	_comic_mode = "situation"
	_descriptor = situation_data.duplicate(true)
	_soldier = {}
	_challenge = {
		"id": str(situation_data.get("challenge_id", "")),
		"tile_type": str(situation_data.get("tile_type", "open_terrain")),
		"name": str(situation_data.get("challenge_name", "")),
		"description": str(situation_data.get("challenge_desc", "")),
	}
	_outcome = {}
	_ensure_ui_initialized()
	visible = true
	_render()
	_start_panel_reveal()
	_play_pop_in()


func advance_or_dismiss() -> void:
	if not visible:
		return
	if _four_panel_active and _revealed_panels < 4:
		_kill_reveal_tween()
		_set_revealed_panels(4)
		return
	dismiss()


func dismiss() -> void:
	if not visible:
		return
	_stop_vo()
	_kill_tweens()
	visible = false
	comic_dismissed.emit()


func get_comic_mode() -> String:
	return _comic_mode


func is_four_panel_active() -> bool:
	return _four_panel_active


func get_revealed_panel_count() -> int:
	return _revealed_panels


func get_burst_text() -> String:
	_ensure_ui_initialized()
	return _burst_label.text


func get_caption_text() -> String:
	_ensure_ui_initialized()
	return _caption_label.text


func get_skip_checkbox() -> CheckBox:
	_ensure_ui_initialized()
	return _skip_checkbox


func get_replay_voice_button() -> Button:
	_ensure_ui_initialized()
	return _replay_voice_button


func _on_surface_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			advance_or_dismiss()


func _on_skip_toggled(pressed: bool) -> void:
	if _syncing_skip:
		return
	skip_comics_toggled.emit(pressed)


func _on_locale_changed(_locale_code: String) -> void:
	if visible and not _descriptor.is_empty():
		_render()
		if _comic_mode in ["result", "interception"]:
			_play_vo()


func _resolve_active_artwork_path() -> String:
	var primary: String = str(_descriptor.get("texture_path", ""))
	if _comic_mode in ["result", "interception"]:
		if AssetLibrary.is_four_panel_comic(primary):
			return primary
		var strip_path: String = str(_descriptor.get("strip_texture_path", ""))
		if not strip_path.is_empty() and AssetLibrary.is_four_panel_comic(strip_path):
			return strip_path
	return primary


func _render() -> void:
	var accent_id: String = str(_descriptor.get("accent_color", "success"))
	var accent_col: Color = ACCENT_COLORS.get(accent_id, ACCENT_COLORS["success"]) as Color
	var fallback_bg: Color = FALLBACK_BG_COLORS.get(accent_id, FALLBACK_BG_COLORS["success"]) as Color

	_card.add_theme_stylebox_override("panel", _make_box(Color(0.06, 0.11, 0.19), accent_col, 5, 14))
	_burst_panel.add_theme_stylebox_override("panel", _make_box(accent_col, Color(0.063, 0.098, 0.157), 4, 12))
	_burst_panel.pivot_offset = _burst_panel.size * 0.5
	_burst_panel.rotation_degrees = -4.0

	var art_path: String = _resolve_active_artwork_path()
	var comic_tex: Texture2D = AssetLibrary.get_comic_panel_texture(art_path)
	var rects: Array[Rect2] = AssetLibrary.get_comic_panel_rects(art_path)

	if comic_tex != null and rects.size() == 4:
		_four_panel_active = true
		_artwork_frame.custom_minimum_size = Vector2(960, 540)
		_artwork_bg.color = Color(0.863, 0.914, 0.961)
		_four_panel_grid.visible = true
		_artwork_rect.visible = false
		_fallback_portrait.visible = false
		for i: int in range(4):
			var atlas := AtlasTexture.new()
			atlas.atlas = comic_tex
			atlas.region = rects[i]
			_panel_textures[i].texture = atlas
	elif comic_tex != null:
		_four_panel_active = false
		_artwork_frame.custom_minimum_size = Vector2(400, 400)
		_artwork_bg.color = fallback_bg
		_four_panel_grid.visible = false
		_artwork_rect.texture = comic_tex
		_artwork_rect.visible = true
		_fallback_portrait.visible = false
	else:
		_four_panel_active = false
		_artwork_frame.custom_minimum_size = Vector2(400, 400)
		_artwork_bg.color = fallback_bg
		_four_panel_grid.visible = false
		_artwork_rect.texture = null
		_artwork_rect.visible = false
		var ch_id: String = str(_challenge.get("id", ""))
		var tile_type: String = str(_challenge.get("tile_type", ""))
		var fb_tex: Texture2D = AssetLibrary.get_challenge_portrait(ch_id, tile_type)
		_fallback_portrait.texture = fb_tex
		_fallback_portrait.visible = (fb_tex != null)

	if _comic_mode == "situation":
		_render_situation_chrome()
	elif _comic_mode == "interception":
		_render_interception_chrome()
	else:
		_render_result_chrome()


func _render_result_chrome() -> void:
	_soldier_badge.visible = true
	_situation_badge.visible = false
	_detail_label.visible = false
	_skip_checkbox.visible = true
	_replay_voice_button.visible = true

	var role_id: String = str(_soldier.get("role", "assault"))
	var role_tex: Texture2D = AssetLibrary.get_role_portrait(role_id)
	_soldier_portrait.texture = role_tex
	_soldier_portrait.visible = (role_tex != null)
	var s_name: String = str(_soldier.get("name", ""))
	var s_gender: String = str(_soldier.get("gender", "m"))
	var role_name: String = _data_str("role", role_id, "name", role_id.capitalize())
	_soldier_label.text = _t("comic.soldier_badge", {"soldier": s_name, "role": role_name})

	var burst_key: String = str(_descriptor.get("burst_key", "comic.burst.combat_success"))
	_burst_label.text = _t(burst_key, {}, "comic_burst")

	var ch_id: String = str(_descriptor.get("challenge_id", _challenge.get("id", "")))
	var tile_type: String = str(_challenge.get("tile_type", "open_terrain"))
	var fallback_ch: String = str(_challenge.get("name", ""))
	if fallback_ch.is_empty():
		fallback_ch = _t("term.tile." + tile_type, {}, "tile_type") if not tile_type.is_empty() else ch_id
	var ch_name: String = _data_str("challenge", ch_id, "name", fallback_ch) if not ch_id.is_empty() else fallback_ch

	var sk_id: String = str(_descriptor.get("skill_id", ""))
	var sk_style: String = str(_descriptor.get("skill_style", "combat"))
	var fallback_sk: String = str(_descriptor.get("skill_name", ""))
	if fallback_sk.is_empty():
		fallback_sk = _t("comic.skill_style." + sk_style)
	var sk_name: String = _data_str("skill", sk_id, "name", fallback_sk) if not sk_id.is_empty() else fallback_sk

	var caption_key: String = str(_descriptor.get("caption_key", "comic.caption.combat_success"))
	_caption_label.text = _tg(caption_key, s_gender, {
		"soldier": s_name,
		"challenge": ch_name,
		"skill": sk_name,
		"damage": int(_outcome.get("damage_taken", 0)),
		"xp": int(_outcome.get("xp_gained", 0)),
		"credits": int(_outcome.get("credits_gained", 0)),
		"bonus": int(_outcome.get("next_attempt_analyzed_bonus", 10)),
	})
	_detail_label.visible = true
	_detail_label.text = _t("comic.result_context", {"challenge": ch_name, "skill": sk_name})

	_continue_button.text = _t("comic.button.continue")
	_replay_voice_button.text = _t("comic.button.replay_voice")
	_skip_checkbox.text = _t("comic.checkbox.skip_future")
	_refresh_voice_button_state()
	_render_result_pills()


func _render_interception_chrome() -> void:
	_soldier_badge.visible = true
	_situation_badge.visible = false
	_skip_checkbox.visible = true
	_replay_voice_button.visible = true

	var p_id: String = str(_soldier.get("id", ""))
	var p_name: String = str(_soldier.get("name", ""))
	var p_gender: String = str(_soldier.get("gender", "m"))
	var p_tex: Texture2D = AssetLibrary.get_pilot_portrait(p_id)
	_soldier_portrait.texture = p_tex
	_soldier_portrait.visible = (p_tex != null)

	var f_nk: String = str(_fighter.get("name_key", ""))
	var f_name: String = _t(f_nk) if not f_nk.is_empty() else str(_fighter.get("name", ""))
	_soldier_label.text = _t("comic.pilot_badge", {"pilot": p_name, "fighter": f_name})

	var burst_key: String = str(_descriptor.get("burst_key", "comic.burst.intercept_destroy"))
	_burst_label.text = _t(burst_key, {}, "comic_burst")

	var ufo_type: String = str(_descriptor.get("ufo_type", _challenge.get("ufo_type", "scout_saucer")))
	var ufo_name: String = _t("geoscape.ufo_type." + ufo_type, {}, "ufo_type")
	var sk_id: String = str(_descriptor.get("skill_id", ""))
	var sk_style: String = str(_descriptor.get("skill_style", "gunnery"))
	var fallback_sk: String = str(_descriptor.get("skill_name", ""))
	if fallback_sk.is_empty():
		fallback_sk = _t("comic.skill_style." + sk_style)
	var sk_name: String = _data_str("pilot_skill", sk_id, "name", fallback_sk) if not sk_id.is_empty() else fallback_sk

	var caption_key: String = str(_descriptor.get("caption_key", "comic.caption.intercept_destroy"))
	_caption_label.text = _tg(caption_key, p_gender, {
		"pilot": p_name,
		"ufo": ufo_name,
		"skill": sk_name,
		"damage": int(_outcome.get("fighter_damage_taken", 0)),
		"credits": int(_outcome.get("credits_gained", 0)),
		"xp": int(_outcome.get("pilot_xp_gained", 0)),
	})
	_detail_label.visible = true
	_detail_label.text = _t("comic.result_context", {"challenge": ufo_name, "skill": sk_name})

	_continue_button.text = _t("comic.button.continue")
	_replay_voice_button.text = _t("comic.button.replay_voice")
	_skip_checkbox.text = _t("comic.checkbox.skip_future")
	_refresh_voice_button_state()
	_render_interception_pills()


func _render_interception_pills() -> void:
	_clear_children(_pills_hbox)
	var roll: int = int(_outcome.get("roll", 0))
	var chance: int = int(_outcome.get("success_chance", _outcome.get("chance", 0)))
	if roll > 0 and chance > 0:
		_add_pill(_t("comic.pill.roll", {"roll": roll, "chance": chance}), Color(0.20, 0.30, 0.44), Color(0.92, 0.96, 1.0))
	var out_type: String = str(_outcome.get("outcome_type", "failed"))
	var xp: int = int(_outcome.get("pilot_xp_gained", 0))
	if xp > 0:
		_add_pill(_t("popup.xp", {"xp": xp}), Color(0.08, 0.32, 0.42), Color(0.0, 0.831, 1.0))
	if out_type == "crash_landed":
		_add_pill(_t("comic.pill.crash_site"), Color(0.36, 0.28, 0.08), Color(1.0, 0.82, 0.40))
	elif out_type == "destroyed":
		var credits: int = int(_outcome.get("credits_gained", 0))
		if credits > 0:
			_add_pill(_t("popup.credits", {"credits": credits}), Color(0.36, 0.28, 0.08), Color(1.0, 0.82, 0.40))
	else:
		var dmg: int = int(_outcome.get("fighter_damage_taken", 0))
		if dmg > 0:
			_add_pill(_t("popup.damage", {"damage": dmg}), Color(0.42, 0.10, 0.14), Color(1.0, 0.45, 0.48))
		if bool(_outcome.get("pilot_knocked_out_for_run", false)):
			_add_pill(_t("popup.ko"), Color(0.08, 0.26, 0.42), Color(0.0, 0.831, 1.0))


func _render_situation_chrome() -> void:
	_soldier_badge.visible = false
	_situation_badge.visible = true
	_detail_label.visible = true
	_skip_checkbox.visible = false
	_replay_voice_button.visible = false

	if bool(_descriptor.get("is_interception", false)):
		var ufo_type: String = str(_descriptor.get("ufo_type", "scout_saucer"))
		var ufo_class_id: String = str(_descriptor.get("ufo_class_id", "ufo_scout"))
		var goal_id: String = str(_descriptor.get("goal", "scout"))
		var ufo_tex: Texture2D = AssetLibrary.get_ufo_icon(ufo_class_id)
		_situation_icon.texture = ufo_tex
		_situation_icon.visible = (ufo_tex != null)
		_situation_kicker.text = _t("intercept.title")
		_situation_title.text = _t("geoscape.ufo_type." + ufo_type, {}, "ufo_type")
		_burst_label.text = _t(str(_descriptor.get("burst_key", "comic.burst.intercept_engage")), {}, "comic_burst")
		_caption_label.text = _t(str(_descriptor.get("caption_key", "comic.situation.caption.interception")))
		_detail_label.text = _t("intercept.ufo_badge_typed", {
			"type": _t("geoscape.ufo_type." + ufo_type, {}, "ufo_type"),
			"goal": _t("geoscape.goal." + goal_id, {}, "ufo_goal"),
			"tier": int(_descriptor.get("tier", 1)),
		})
		_continue_button.text = _t("comic.situation.back_button")
		_clear_children(_pills_hbox)
		_add_pill(_t("comic.situation.pill.tier", {"tier": int(_descriptor.get("tier", 1))}), Color(0.14, 0.24, 0.38), Color(0.0, 0.831, 1.0))
		return

	var ch_id: String = str(_descriptor.get("challenge_id", ""))
	var tile_type: String = str(_descriptor.get("tile_type", "open_terrain"))
	var icon_tex: Texture2D = AssetLibrary.get_challenge_portrait(ch_id, tile_type)
	_situation_icon.texture = icon_tex
	_situation_icon.visible = (icon_tex != null)
	_situation_kicker.text = _t("comic.situation.header")
	_situation_title.text = _data_str("challenge", ch_id, "name", str(_descriptor.get("challenge_name", ch_id)))

	var burst_key: String = str(_descriptor.get("burst_key", "comic.situation.burst.open_terrain"))
	_burst_label.text = _t(burst_key, {}, "comic_burst")

	var caption_key: String = str(_descriptor.get("caption_key", "comic.situation.caption.open_terrain"))
	_caption_label.text = _t(caption_key)
	_detail_label.text = _data_str("challenge", ch_id, "description", str(_descriptor.get("challenge_desc", "")))
	_continue_button.text = _t("comic.situation.back_button")

	_clear_children(_pills_hbox)
	var tier: int = int(_descriptor.get("tier", 1))
	_add_pill(_t("comic.situation.pill.tier", {"tier": tier}), Color(0.14, 0.24, 0.38), Color(0.0, 0.831, 1.0))
	var dmg: int = int(_descriptor.get("fail_damage", 2))
	_add_pill(_t("comic.situation.pill.fail_damage", {"damage": dmg}), Color(0.42, 0.12, 0.14), Color(1.0, 0.48, 0.48))
	if bool(_descriptor.get("analyzed_bonus_active", false)):
		var gd: Node = _get_game_data()
		var retry_b: int = int(gd.get("retry_analyzed_bonus")) if gd != null else 10
		_add_pill(_t("popup.analyzed", {"bonus": retry_b}), Color(0.38, 0.26, 0.08), Color(1.0, 0.72, 0.02))
	var ptags: Array = _descriptor.get("prominent_tags", []) as Array
	if not ptags.is_empty():
		var tags_upper: Array[String] = []
		for rt: Variant in ptags:
			tags_upper.append(_t("term.tag." + str(rt), {}, "action_tag"))
		_add_pill(
			_t("comic.situation.pill.counters", {"tags": ", ".join(tags_upper)}),
			Color(0.36, 0.28, 0.06),
			Color(1.0, 0.84, 0.30)
		)


func _render_result_pills() -> void:
	_clear_children(_pills_hbox)
	var roll: int = int(_outcome.get("roll", 0))
	var chance: int = int(_outcome.get("chance", 0))
	if roll > 0 and chance > 0:
		_add_pill(_t("comic.pill.roll", {"roll": roll, "chance": chance}), Color(0.20, 0.30, 0.44), Color(0.92, 0.96, 1.0))

	if bool(_outcome.get("success", false)):
		var xp: int = int(_outcome.get("xp_gained", 0))
		if xp > 0:
			_add_pill(_t("popup.xp", {"xp": xp}), Color(0.08, 0.32, 0.42), Color(0.0, 0.831, 1.0))
		var credits: int = int(_outcome.get("credits_gained", 0))
		if credits > 0:
			_add_pill(_t("popup.credits", {"credits": credits}), Color(0.36, 0.28, 0.08), Color(1.0, 0.82, 0.40))
		var tech_loot: Dictionary = _outcome.get("alien_tech_loot", {}) as Dictionary
		if not tech_loot.is_empty():
			if bool(tech_loot.get("is_duplicate", false)):
				var dup_cr: int = int(tech_loot.get("credits_awarded", 0))
				_add_pill(_t("comic.pill.dup_tech", {"credits": dup_cr}), Color(0.36, 0.26, 0.08), Color(1.0, 0.82, 0.40))
			else:
				_add_pill(_t("popup.new_tech"), Color(0.34, 0.12, 0.42), Color(0.878, 0.251, 0.984))
	else:
		var dmg: int = int(_outcome.get("damage_taken", 0))
		if dmg > 0:
			_add_pill(_t("popup.damage", {"damage": dmg}), Color(0.42, 0.10, 0.14), Color(1.0, 0.45, 0.48))
		if bool(_outcome.get("knocked_out_for_run", false)):
			_add_pill(_t("popup.ko"), Color(0.08, 0.26, 0.42), Color(0.0, 0.831, 1.0))
		else:
			var bonus: int = int(_outcome.get("next_attempt_analyzed_bonus", 10))
			_add_pill(_t("popup.analyzed", {"bonus": bonus}), Color(0.38, 0.26, 0.08), Color(1.0, 0.72, 0.02))


func _start_panel_reveal() -> void:
	_kill_reveal_tween()
	if not _four_panel_active:
		_revealed_panels = 1
		return
	_set_revealed_panels(1)
	if DisplayServer.get_name().to_lower() == "headless":
		return
	_reveal_tween = create_tween()
	for idx: int in range(1, 4):
		var target_count: int = idx + 1
		_reveal_tween.tween_interval(0.18)
		_reveal_tween.tween_callback(func() -> void:
			_set_revealed_panels(target_count)
			var slot: PanelContainer = _panel_slots[idx]
			slot.pivot_offset = slot.size * 0.5
			slot.scale = Vector2(0.90, 0.90)
			var pop := create_tween()
			pop.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			pop.tween_property(slot, "scale", Vector2.ONE, 0.14)
		)


func _set_revealed_panels(count: int) -> void:
	_revealed_panels = clampi(count, 1, 4)
	for i: int in range(_panel_slots.size()):
		var vis: bool = (i < _revealed_panels)
		_panel_slots[i].modulate = Color(1, 1, 1, 1) if vis else Color(1, 1, 1, 0.08)
		_panel_slots[i].scale = Vector2.ONE


func _add_pill(text: String, bg: Color, fg: Color) -> void:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _make_box(bg, fg, 2, 8))
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 10)
	m.add_theme_constant_override("margin_right", 10)
	m.add_theme_constant_override("margin_top", 3)
	m.add_theme_constant_override("margin_bottom", 3)
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 14)
	l.add_theme_color_override("font_color", fg)
	m.add_child(l)
	p.add_child(m)
	_pills_hbox.add_child(p)


func _play_pop_in() -> void:
	if _active_tween != null and _active_tween.is_valid():
		_active_tween.kill()
	if DisplayServer.get_name().to_lower() == "headless":
		_card.scale = Vector2.ONE
		return
	_card.pivot_offset = _card.size * 0.5
	_card.scale = Vector2(0.88, 0.88)
	_active_tween = create_tween()
	_active_tween.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_active_tween.tween_property(_card, "scale", Vector2(1.02, 1.02), 0.12)
	_active_tween.tween_property(_card, "scale", Vector2.ONE, 0.08)


func _kill_reveal_tween() -> void:
	if _reveal_tween != null and _reveal_tween.is_valid():
		_reveal_tween.kill()
	_reveal_tween = null


func _kill_tweens() -> void:
	_kill_reveal_tween()
	if _active_tween != null and _active_tween.is_valid():
		_active_tween.kill()
	_active_tween = null


func _clear_children(container: Node) -> void:
	while container.get_child_count() > 0:
		var child: Node = container.get_child(0)
		container.remove_child(child)
		child.queue_free()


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


func _t(key: String, params: Dictionary = {}, context: String = "") -> String:
	var loc: Node = _get_loc()
	if loc != null and loc.has_method("t"):
		return str(loc.call("t", key, params, context))
	return key


func _tg(key: String, gender: String, params: Dictionary = {}, context: String = "") -> String:
	var loc: Node = _get_loc()
	if loc != null and loc.has_method("tg"):
		return str(loc.call("tg", key, gender, params, context))
	return key


func _data_str(domain: String, record_id: String, field: String, fallback: String = "") -> String:
	var loc: Node = _get_loc()
	if loc != null and loc.has_method("data_str"):
		return str(loc.call("data_str", domain, record_id, field, fallback))
	return fallback


func _on_replay_voice_pressed() -> void:
	if _comic_mode in ["result", "interception"]:
		_play_vo()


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


func _play_vo() -> void:
	if not (_comic_mode in ["result", "interception"]):
		return
	var cue_id: String = str(_descriptor.get("vo_cue_id", ""))
	if cue_id.is_empty():
		return
	var am: Node = _get_audio()
	if am != null and am.has_method("play_voice"):
		am.call("play_voice", cue_id)


func _stop_vo() -> void:
	var am: Node = _get_audio()
	if am != null and am.has_method("stop_voice"):
		am.call("stop_voice")


func _get_game_data() -> Node:
	var ml: MainLoop = Engine.get_main_loop()
	if ml is SceneTree:
		return (ml as SceneTree).root.get_node_or_null("GameData")
	return null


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
