# res://scripts/geoscape/interception_modal.gd
# Modal overlay presenting Fighter vs. UFO Interception odds and gendered outcomes (GDD v1.1).
class_name InterceptionModal
extends Control

signal interception_finished(result: Dictionary)
signal break_off_requested(fighter_id: String)

const BAND_COLORS: Dictionary = {
	"green": Color(0.18, 0.62, 0.36),
	"yellow": Color(0.78, 0.58, 0.14),
	"red": Color(0.76, 0.22, 0.26),
}

const UFO_COMIC_FALLBACKS: Dictionary = {
	"scout_saucer": "res://assets/comics/challenges/zippy_ambush_drone.png",
	"harvester_barge": "res://assets/comics/challenges/gravity_ripple_field.png",
	"comms_cruiser": "res://assets/comics/challenges/mind_hum_beacon.png",
	"raider_corvette": "res://assets/comics/challenges/zapper_sentry_turret.png",
	"dreadnought_carrier": "res://assets/comics/challenges/star_knight_vanguard.png",
}

var _sim: GeoscapeSim
var _fighter: Dictionary = {}
var _pilot: Dictionary = {}
var _ufo: Dictionary = {}
var _last_result: Dictionary = {}
var _ui_initialized: bool = false

var _header_title: Label
var _ufo_badge: Label
var _pilot_title: Label
var _pilot_attrs_label: Label
var _fighter_hp_bar: ProgressBar
var _fighter_hp_label: Label
var _skills_vbox: VBoxContainer
var _result_panel: PanelContainer
var _result_label: Label
var _break_off_button: Button
var _close_button: Button
var _fighters_bar: HBoxContainer
var _ufo_comic_panel: PanelContainer
var _ufo_comic_bg: ColorRect
var _ufo_comic_texture: TextureRect
var _ufo_burst_panel: PanelContainer
var _ufo_burst_label: Label
var _situation_expand_button: Button
var _expand_badge_label: Label
var _comic_modal: ChallengeComicModal


func _ready() -> void:
	_ensure_ui_initialized()
	if not _fighter.is_empty():
		_render()


func _ensure_ui_initialized() -> void:
	if _ui_initialized:
		return
	_header_title = $CenterContainer/ModalPanel/ModalMargin/ModalVBox/HeaderHBox/HeaderTitle
	_ufo_badge = $CenterContainer/ModalPanel/ModalMargin/ModalVBox/HeaderHBox/UfoBadge
	_pilot_title = $CenterContainer/ModalPanel/ModalMargin/ModalVBox/PilotCard/PilotMargin/PilotVBox/PilotTitle
	_pilot_attrs_label = $CenterContainer/ModalPanel/ModalMargin/ModalVBox/PilotCard/PilotMargin/PilotVBox/PilotAttrsLabel
	_fighter_hp_bar = $CenterContainer/ModalPanel/ModalMargin/ModalVBox/PilotCard/PilotMargin/PilotVBox/HpRowHBox/FighterHpBar
	_fighter_hp_label = $CenterContainer/ModalPanel/ModalMargin/ModalVBox/PilotCard/PilotMargin/PilotVBox/HpRowHBox/FighterHpLabel
	_skills_vbox = $CenterContainer/ModalPanel/ModalMargin/ModalVBox/SkillsVBox
	_result_panel = $CenterContainer/ModalPanel/ModalMargin/ModalVBox/ResultPanel
	_result_label = $CenterContainer/ModalPanel/ModalMargin/ModalVBox/ResultPanel/ResultMargin/ResultLabel
	_break_off_button = $CenterContainer/ModalPanel/ModalMargin/ModalVBox/FooterHBox/BreakOffButton
	_close_button = $CenterContainer/ModalPanel/ModalMargin/ModalVBox/FooterHBox/CloseButton

	var modal_vbox: VBoxContainer = $CenterContainer/ModalPanel/ModalMargin/ModalVBox
	var pilot_card: PanelContainer = $CenterContainer/ModalPanel/ModalMargin/ModalVBox/PilotCard
	var encounter_hbox := HBoxContainer.new()
	encounter_hbox.name = "EncounterHBox"
	encounter_hbox.add_theme_constant_override("separation", 14)
	modal_vbox.add_child(encounter_hbox)
	modal_vbox.move_child(encounter_hbox, 1)

	# Left: 240x240 vivid UFO interception comic panel + angled SFX starburst
	_ufo_comic_panel = PanelContainer.new()
	_ufo_comic_panel.name = "UfoComicPanel"
	_ufo_comic_panel.custom_minimum_size = Vector2(248, 248)
	_ufo_comic_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_ufo_comic_panel.add_theme_stylebox_override("panel", _make_box(Color(0.06, 0.11, 0.19), Color(0.0, 0.831, 1.0), 4, 12))
	var art_holder := Control.new()
	art_holder.custom_minimum_size = Vector2(240, 240)
	art_holder.clip_contents = true
	art_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ufo_comic_panel.add_child(art_holder)

	_ufo_comic_bg = ColorRect.new()
	_ufo_comic_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ufo_comic_bg.color = Color(0.08, 0.16, 0.28)
	_ufo_comic_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art_holder.add_child(_ufo_comic_bg)

	_ufo_comic_texture = TextureRect.new()
	_ufo_comic_texture.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ufo_comic_texture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_ufo_comic_texture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_ufo_comic_texture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art_holder.add_child(_ufo_comic_texture)

	_ufo_burst_panel = PanelContainer.new()
	_ufo_burst_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_ufo_burst_panel.offset_left = -168.0
	_ufo_burst_panel.offset_top = 8.0
	_ufo_burst_panel.offset_right = -8.0
	_ufo_burst_panel.offset_bottom = 48.0
	_ufo_burst_panel.rotation_degrees = -6.0
	_ufo_burst_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bm := MarginContainer.new()
	bm.add_theme_constant_override("margin_left", 8)
	bm.add_theme_constant_override("margin_right", 8)
	bm.add_theme_constant_override("margin_top", 2)
	bm.add_theme_constant_override("margin_bottom", 2)
	bm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ufo_burst_label = Label.new()
	_ufo_burst_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ufo_burst_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_ufo_burst_label.add_theme_font_size_override("font_size", 18)
	_ufo_burst_label.add_theme_color_override("font_color", Color.WHITE)
	_ufo_burst_label.add_theme_color_override("font_outline_color", Color(0.063, 0.098, 0.157))
	_ufo_burst_label.add_theme_constant_override("outline_size", 5)
	_ufo_burst_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bm.add_child(_ufo_burst_label)
	_ufo_burst_panel.add_child(bm)
	art_holder.add_child(_ufo_burst_panel)

	# Clickable overlay + corner badge to expand 4-panel UFO Situation Comic (works in Fast Mode)
	_situation_expand_button = Button.new()
	_situation_expand_button.name = "UfoSituationExpandButton"
	_situation_expand_button.set_anchors_preset(Control.PRESET_FULL_RECT)
	_situation_expand_button.flat = true
	_situation_expand_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_situation_expand_button.pressed.connect(open_ufo_situation_comic)
	art_holder.add_child(_situation_expand_button)

	var expand_badge := PanelContainer.new()
	expand_badge.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	expand_badge.offset_left = -82.0
	expand_badge.offset_top = -30.0
	expand_badge.offset_right = -6.0
	expand_badge.offset_bottom = -6.0
	expand_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	expand_badge.add_theme_stylebox_override("panel", _make_box(Color(0.06, 0.11, 0.19, 0.88), Color(0.0, 0.831, 1.0), 2, 6))
	var em := MarginContainer.new()
	em.mouse_filter = Control.MOUSE_FILTER_IGNORE
	em.add_theme_constant_override("margin_left", 6)
	em.add_theme_constant_override("margin_right", 6)
	em.add_theme_constant_override("margin_top", 2)
	em.add_theme_constant_override("margin_bottom", 2)
	var el := Label.new()
	el.mouse_filter = Control.MOUSE_FILTER_IGNORE
	el.text = _t("mission.situation.expand_badge")
	el.add_theme_font_size_override("font_size", 11)
	el.add_theme_color_override("font_color", Color(0.85, 0.96, 1.0))
	_expand_badge_label = el
	em.add_child(el)
	expand_badge.add_child(em)
	art_holder.add_child(expand_badge)

	var tm_sit: Node = _get_tooltip_manager()
	if tm_sit != null and tm_sit.has_method("bind_control"):
		tm_sit.call("bind_control", _situation_expand_button, func() -> Dictionary:
			var ut: String = str(_ufo.get("ufo_type", "scout_saucer"))
			return {
				"title": _t("geoscape.ufo_type." + ut, {}, "ufo_type"),
				"summary": _t("comic.situation.caption.interception"),
				"details": "",
				"accent_color": Color(0.0, 0.831, 1.0),
			}
		)

	encounter_hbox.add_child(_ufo_comic_panel)

	var comic_packed: PackedScene = ResourceLoader.load("res://scenes/mission/challenge_comic_modal.tscn") as PackedScene
	if comic_packed != null:
		_comic_modal = comic_packed.instantiate() as ChallengeComicModal
		_comic_modal.z_index = 40
		_comic_modal.visible = false
		_comic_modal.skip_comics_toggled.connect(func(skip: bool) -> void:
			var ml: MainLoop = Engine.get_main_loop()
			if ml is SceneTree:
				var am: Node = (ml as SceneTree).root.get_node_or_null("AudioManager")
				if am != null and am.has_method("set_show_challenge_comics"):
					am.call("set_show_challenge_comics", not skip)
		)
		add_child(_comic_modal)

	# Right: engaged fighters bar + PilotCard
	var right_vbox := VBoxContainer.new()
	right_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_vbox.add_theme_constant_override("separation", 8)
	encounter_hbox.add_child(right_vbox)

	_fighters_bar = HBoxContainer.new()
	_fighters_bar.add_theme_constant_override("separation", 6)
	right_vbox.add_child(_fighters_bar)
	modal_vbox.remove_child(pilot_card)
	right_vbox.add_child(pilot_card)

	_break_off_button.pressed.connect(_on_break_off_pressed)
	_close_button.pressed.connect(_on_close_pressed)

	var loc: Node = _get_loc()
	if loc != null and loc.has_signal("locale_changed") and not loc.is_connected("locale_changed", _on_locale_changed):
		loc.connect("locale_changed", _on_locale_changed)

	_ui_initialized = true


func _exit_tree() -> void:
	var loc: Node = _get_loc()
	if loc != null and loc.has_signal("locale_changed") and loc.is_connected("locale_changed", _on_locale_changed):
		loc.disconnect("locale_changed", _on_locale_changed)


func open_interception(sim: GeoscapeSim, fighter: Dictionary, pilot: Dictionary, ufo: Dictionary) -> void:
	_sim = sim
	_fighter = fighter
	_pilot = pilot
	_ufo = ufo
	_last_result = {}
	visible = true
	_ensure_ui_initialized()
	_render()


func get_header_title_text() -> String:
	return _header_title.text if _header_title != null else ""


func get_ufo_comic_texture() -> Texture2D:
	return _ufo_comic_texture.texture if _ufo_comic_texture != null else null


func get_interception_burst_text() -> String:
	return _ufo_burst_label.text if _ufo_burst_label != null else ""


func get_situation_expand_button() -> Button:
	_ensure_ui_initialized()
	return _situation_expand_button


func get_comic_modal() -> ChallengeComicModal:
	_ensure_ui_initialized()
	return _comic_modal


func open_ufo_situation_comic() -> bool:
	_ensure_ui_initialized()
	if _comic_modal == null or _ufo.is_empty():
		return false
	var sit: Dictionary = ChallengeComicResolver.resolve_interception_situation_comic(_ufo)
	_comic_modal.present_situation(sit)
	_play_sfx("ui_click")
	return true


func _on_locale_changed(_locale_code: String) -> void:
	if visible and not _fighter.is_empty():
		_render()


func _render() -> void:
	_header_title.text = _t("intercept.title")
	_break_off_button.text = _t("intercept.button.break_off")
	_close_button.text = _t("intercept.button.close")

	var goal_id: String = str(_ufo.get("goal", "scout"))
	var ufo_type_id: String = str(_ufo.get("ufo_type", "scout_saucer"))
	var ufo_class_id: String = str(_ufo.get("ufo_class_id", "ufo_scout"))
	var tier: int = int(_ufo.get("tier", 1))
	var badge_text: String = _t("intercept.ufo_badge_typed", {
		"type": _t("geoscape.ufo_type." + ufo_type_id, {}, "ufo_type"),
		"goal": _t("geoscape.goal." + goal_id, {}, "ufo_goal"),
		"tier": tier,
	})
	var gd_u: Node = _get_game_data()
	if gd_u != null and gd_u.has_method("get_ufo_class"):
		var ucls: Dictionary = gd_u.call("get_ufo_class", ufo_class_id) as Dictionary
		var wtags: Array = ucls.get("prominent_tags", []) as Array
		if not wtags.is_empty():
			var loc_wtags: Array[String] = []
			for wt: Variant in wtags:
				loc_wtags.append(_t("term.pilot_tag." + str(wt), {}, "pilot_tag"))
			badge_text += "  |  " + _t("intercept.ufo_weakpoints", {"tags": ", ".join(loc_wtags)})
	_ufo_badge.text = badge_text
	if _expand_badge_label != null:
		_expand_badge_label.text = _t("mission.situation.expand_badge")
	_refresh_ufo_comic_panel()

	_clear_children(_fighters_bar)
	var engaged: Array[Dictionary] = []
	if _sim != null and not _ufo.is_empty():
		engaged = _sim.get_engaged_fighters_for_ufo(str(_ufo.get("id", "")))
	_fighters_bar.visible = not engaged.is_empty()
	for ef: Dictionary in engaged:
		var ef_id: String = str(ef.get("id", ""))
		var is_active: bool = (ef_id == str(_fighter.get("id", "")))
		var p_id: String = str(ef.get("pilot_id", ""))
		var p_dict: Dictionary = _sim.state.get_pilot(p_id) if (_sim != null and _sim.state != null) else {}
		var chip := HBoxContainer.new()
		chip.add_theme_constant_override("separation", 3)
		var sel_btn := Button.new()
		sel_btn.text = _t("intercept.fighter_chip", {
			"fighter": str(ef.get("name", ef_id)),
			"pilot": str(p_dict.get("name", p_id)),
			"hp": int(ef.get("hp", 0)),
		})
		sel_btn.disabled = is_active
		sel_btn.pressed.connect(func() -> void:
			_fighter = ef
			_pilot = p_dict
			_render()
		)
		chip.add_child(sel_btn)
		var ret_btn := Button.new()
		ret_btn.text = _t("intercept.button.return_one")
		ret_btn.pressed.connect(_on_return_single_fighter_pressed.bind(ef_id))
		chip.add_child(ret_btn)
		_fighters_bar.add_child(chip)

	var fighter_name: String = _get_fighter_name()
	_pilot_title.text = _t("intercept.pilot_header", {
		"pilot": str(_pilot.get("name", "")),
		"fighter": fighter_name,
	})

	var attrs: Dictionary = _pilot.get("attributes", {}) as Dictionary
	_pilot_attrs_label.text = _t("intercept.pilot_attrs", {
		"gunnery": int(attrs.get("gunnery", 5)),
		"evasion": int(attrs.get("evasion", 5)),
		"systems": int(attrs.get("systems", 5)),
	})

	var hp: int = int(_fighter.get("hp", 0))
	var max_hp: int = maxi(1, int(_fighter.get("max_hp", 10)))
	_fighter_hp_bar.min_value = 0.0
	_fighter_hp_bar.max_value = float(max_hp)
	_fighter_hp_bar.value = float(hp)
	_fighter_hp_label.text = _t("intercept.fighter_hp", {"hp": hp, "max_hp": max_hp})

	_clear_children(_skills_vbox)

	var ufo_alive: bool = (_sim != null and not _sim.state.get_ufo(str(_ufo.get("id", ""))).is_empty())
	var can_retry: bool = ufo_alive and not engaged.is_empty()

	if not _last_result.is_empty():
		_result_panel.visible = true
		_close_button.visible = true
		_break_off_button.visible = can_retry
		if can_retry:
			_break_off_button.text = _t("intercept.button.disengage")
		_skills_vbox.visible = can_retry
		_result_label.text = _format_result_text(_last_result)
		var out_type: String = str(_last_result.get("outcome_type", "failed"))
		var r_col := Color(0.478, 0.898, 0.510)
		if out_type == "crash_landed":
			r_col = Color(1.000, 0.820, 0.400)
		elif out_type == "failed":
			r_col = Color(1.000, 0.450, 0.450)
		_result_label.add_theme_color_override("font_color", r_col)
		if not can_retry:
			return
		# Auto-switch active fighter if the previous one was destroyed/returned
		if int(_fighter.get("hp", 0)) <= 0 or str(_fighter.get("status", "")) != "engaged":
			_fighter = engaged[0]
			_pilot = _sim.state.get_pilot(str(_fighter.get("pilot_id", "")))
	else:
		_skills_vbox.visible = true
		_result_panel.visible = false
		_break_off_button.visible = true
		_close_button.visible = false

	if _sim == null or _sim.interception_resolver == null:
		return

	var diff_tier: String = _sim.state.difficulty_tier if _sim.state != null else "cadet"
	var global_effs: Array = _sim.state.active_global_effects if _sim.state != null else []
	var wing_cnt: int = _sim.get_wingman_count(str(_fighter.get("id", "")), str(_ufo.get("id", "")))
	var previews: Array[Dictionary] = _sim.interception_resolver.evaluate_pilot_skills(
		_pilot, _fighter, _ufo, diff_tier, global_effs, wing_cnt
	)
	for p: Dictionary in previews:
		_skills_vbox.add_child(_build_skill_button(p))


func _build_skill_button(preview: Dictionary) -> Button:
	var sid: String = str(preview.get("skill_id", ""))
	var band: String = str(preview.get("color_band", "yellow"))
	var band_col: Color = BAND_COLORS.get(band, Color(0.45, 0.50, 0.60)) as Color
	var can_use: bool = bool(preview.get("can_use", true))
	var is_prominent: bool = bool(preview.get("is_prominent_counter", false))
	var cd_rem: int = int(preview.get("cooldown_remaining", 0))
	var uses_cons: bool = bool(preview.get("uses_consumable", false))
	var ch_rem: int = int(preview.get("charges_remaining", -1))

	var btn := Button.new()
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(0, 66)
	btn.disabled = not can_use
	btn.pressed.connect(_on_skill_pressed.bind(sid))

	var b_border: Color = Color(1.0, 0.820, 0.400) if (is_prominent and can_use) else band_col.lightened(0.30)
	UiButtonStyler.style_button_with_disabled(
		btn,
		band_col.darkened(0.25), b_border,
		band_col.darkened(0.10), Color(0.0, 0.831, 1.0),
		band_col.darkened(0.32), Color(1.0, 0.820, 0.400),
		Color(0.12, 0.16, 0.22), Color(0.26, 0.32, 0.42),
		2, 8, 12.0, 8.0
	)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 6)
	btn.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_theme_constant_override("separation", 2)
	margin.add_child(vbox)

	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(top)

	var name_lbl := Label.new()
	name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var prefix: String = ""
	if is_prominent:
		prefix += "[" + _t("skill.badge.counter", {}, "badge") + "] "
	name_lbl.text = prefix + str(preview.get("skill_name", sid))
	if uses_cons:
		name_lbl.text += " (%d/3)" % maxi(0, ch_rem)
	elif cd_rem > 0:
		name_lbl.text += " [" + _t("skill.badge.cd", {"count": cd_rem}, "cooldown") + "]"
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.add_theme_font_size_override("font_size", 15)
	top.add_child(name_lbl)

	var odds_lbl := Label.new()
	odds_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	odds_lbl.text = _t("intercept.skill.odds_line", {
		"success": int(preview.get("success_chance", 10)),
		"crash": int(preview.get("crash_land_chance", 5)),
	})
	odds_lbl.add_theme_font_size_override("font_size", 13)
	odds_lbl.add_theme_color_override("font_color", band_col.lightened(0.55))
	top.add_child(odds_lbl)

	var desc_lbl := Label.new()
	desc_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	desc_lbl.text = _t("intercept.skill.subline", {
		"desc": str(preview.get("skill_desc", "")),
		"dmg": int(preview.get("fail_damage_preview", 2)),
	})
	desc_lbl.add_theme_font_size_override("font_size", 11)
	desc_lbl.add_theme_color_override("font_color", Color(0.86, 0.92, 1.0))
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(desc_lbl)

	var tm: Node = _get_tooltip_manager()
	if tm != null and tm.has_method("bind_control"):
		tm.call("bind_control", btn, func() -> Dictionary:
			var bd: Dictionary = preview.get("breakdown", {}) as Dictionary
			var d_lines: Array[String] = [
				_t("intercept.tooltip.breakdown", {
					"base": int(bd.get("base", 42)),
					"attr": int(bd.get("attribute_bonus", 0)),
					"skill": int(bd.get("skill_bonus", 0)),
					"gear": int(bd.get("gear_bonus", 0)),
					"prominent": int(bd.get("prominent_bonus", 0)),
					"wingman": int(bd.get("wingman_bonus", 0)),
					"diff": int(bd.get("effective_difficulty", 0)),
					"chance": int(preview.get("success_chance", 10)),
				})
			]
			return {
				"title": str(preview.get("skill_name", sid)),
				"summary": str(preview.get("skill_desc", "")),
				"details": "\n".join(d_lines),
				"accent_color": band_col.lightened(0.35),
			}
		)

	return btn


func _on_skill_pressed(skill_id: String) -> void:
	if _sim == null:
		return
	var res: Dictionary = _sim.resolve_fighter_interception(
		str(_fighter.get("id", "")),
		str(_ufo.get("id", "")),
		skill_id
	)
	_play_sfx("skill_combat")
	var ot: String = str(res.get("outcome_type", "failed"))
	if ot == "crash_landed" or ot == "destroyed":
		_play_sfx("challenge_success")
	else:
		_play_sfx("soldier_ko" if bool(res.get("pilot_knocked_out_for_run", false)) else "challenge_fail")
	_last_result = res
	var acted_pilot: Dictionary = _pilot.duplicate(true)
	var acted_fighter: Dictionary = _fighter.duplicate(true)
	var acted_ufo: Dictionary = _ufo.duplicate(true)
	_render()

	var settings: Dictionary = {}
	var ml: MainLoop = Engine.get_main_loop()
	if ml is SceneTree:
		var am: Node = (ml as SceneTree).root.get_node_or_null("AudioManager")
		if am != null and am.has_method("get_settings"):
			settings = am.call("get_settings") as Dictionary
	if _comic_modal != null and not ChallengeComicResolver.should_skip_comics(settings):
		var gd: Node = _get_game_data()
		var skill_def: Dictionary = gd.call("get_pilot_skill", skill_id) as Dictionary if (gd != null and gd.has_method("get_pilot_skill")) else {"id": skill_id}
		var desc: Dictionary = ChallengeComicResolver.resolve_interception_panel(acted_ufo, res, skill_def)
		var skip_checked: bool = not bool(settings.get("show_challenge_comics", true))
		_comic_modal.present_interception(desc, acted_pilot, acted_fighter, acted_ufo, res, skip_checked)


func _on_return_single_fighter_pressed(fighter_id: String) -> void:
	_play_sfx("ui_cancel")
	if _sim != null:
		_sim.return_fighter_to_base(fighter_id)
		var remaining: Array[Dictionary] = _sim.get_engaged_fighters_for_ufo(str(_ufo.get("id", "")))
		if not remaining.is_empty():
			_fighter = remaining[0]
			_pilot = _sim.state.get_pilot(str(_fighter.get("pilot_id", "")))
			_render()
			return
	visible = false
	break_off_requested.emit(fighter_id)


func _on_break_off_pressed() -> void:
	_play_sfx("ui_cancel")
	var fid: String = str(_fighter.get("id", ""))
	if _sim != null:
		var engaged: Array[Dictionary] = _sim.get_engaged_fighters_for_ufo(str(_ufo.get("id", "")))
		for ef: Dictionary in engaged:
			_sim.return_fighter_to_base(str(ef.get("id", "")))
		if engaged.is_empty():
			_sim.return_fighter_to_base(fid)
	visible = false
	break_off_requested.emit(fid)


func _on_close_pressed() -> void:
	_play_sfx("ui_cancel")
	visible = false
	interception_finished.emit(_last_result)


func _format_result_text(res: Dictionary) -> String:
	var pilot_name: String = str(res.get("pilot_name", _pilot.get("name", "")))
	var gender: String = str(res.get("pilot_gender", _pilot.get("gender", "m")))
	var out_type: String = str(res.get("outcome_type", "failed"))

	if out_type == "crash_landed":
		return _tg("intercept.result.crash_landed", gender, {
			"pilot": pilot_name,
			"xp": int(res.get("pilot_xp_gained", 0)),
		})
	elif out_type == "destroyed":
		return _tg("intercept.result.destroyed", gender, {
			"pilot": pilot_name,
			"credits": int(res.get("credits_gained", 0)),
			"exhaustion": int(res.get("exhaustion_gained", 0)),
			"xp": int(res.get("pilot_xp_gained", 0)),
		})
	elif bool(res.get("pilot_knocked_out_for_run", false)):
		return _tg("intercept.result.pilot_ko", gender, {
			"pilot": pilot_name,
			"dmg": int(res.get("fighter_damage_taken", 0)),
		})
	return _tg("intercept.result.failed", gender, {
		"pilot": pilot_name,
		"dmg": int(res.get("fighter_damage_taken", 0)),
		"hp": int(res.get("fighter_remaining_hp", 0)),
	})


func _refresh_ufo_comic_panel() -> void:
	if _ufo_comic_panel == null:
		return
	var show_comics: bool = true
	var ml: MainLoop = Engine.get_main_loop()
	if ml is SceneTree:
		var am: Node = (ml as SceneTree).root.get_node_or_null("AudioManager")
		if am != null and am.has_method("get_settings"):
			show_comics = bool((am.call("get_settings") as Dictionary).get("show_challenge_comics", true))
	_ufo_comic_panel.visible = show_comics
	if not show_comics:
		return
	var desc: Dictionary = ChallengeComicResolver.resolve_interception_panel(_ufo, _last_result)
	var accent_id: String = str(desc.get("accent_color", "ko"))
	var accent_col: Color = ChallengeComicModal.ACCENT_COLORS.get(accent_id, Color(0.0, 0.831, 1.0)) as Color
	_ufo_comic_panel.add_theme_stylebox_override("panel", _make_box(Color(0.06, 0.11, 0.19), accent_col, 4, 12))
	if _ufo_comic_bg != null:
		_ufo_comic_bg.color = accent_col.darkened(0.65)
	_ufo_burst_panel.add_theme_stylebox_override("panel", _make_box(accent_col, Color(0.063, 0.098, 0.157), 3, 8))
	_ufo_burst_label.text = _t(str(desc.get("burst_key", "comic.burst.intercept_engage")), {}, "comic_burst")
	var tex: Texture2D = AssetLibrary.get_comic_panel_texture(str(desc.get("texture_path", "")))
	if tex == null:
		var ufo_type: String = str(desc.get("ufo_type", "scout_saucer"))
		var fallback_path: String = str(UFO_COMIC_FALLBACKS.get(ufo_type, "res://assets/comics/challenges/zippy_ambush_drone.png"))
		tex = AssetLibrary.get_comic_panel_texture(fallback_path)
	if tex == null:
		tex = AssetLibrary.get_comic_panel_texture("res://assets/aliens/hover_drone.png")
	_ufo_comic_texture.texture = tex


func _get_fighter_name() -> String:
	var key: String = str(_fighter.get("name_key", ""))
	if not key.is_empty():
		return _t(key)
	return str(_fighter.get("name", ""))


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


func _get_loc() -> Node:
	var loop: MainLoop = Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root.get_node_or_null("Loc")
	return null


func _get_game_data() -> Node:
	var loop: MainLoop = Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root.get_node_or_null("GameData")
	return null


func _get_tooltip_manager() -> Node:
	var loop: MainLoop = Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root.get_node_or_null("TooltipManager")
	return null


func _play_sfx(cue_id: String) -> void:
	var loop: MainLoop = Engine.get_main_loop()
	if loop is SceneTree:
		var am: Node = (loop as SceneTree).root.get_node_or_null("AudioManager")
		if am != null and am.has_method("play_sfx"):
			am.call("play_sfx", cue_id)
