# res://scripts/mission/challenge_comic_resolver.gd
# Pure archetype selector and multi-layer skip resolver for Comic-Book Result Panels (GDD v1.2).
# Always checks res://assets/comics/overrides/<challenge_id>_<success|fail>.png before
# falling back to the 15 reusable archetype panels in res://assets/comics/.
class_name ChallengeComicResolver
extends RefCounted

const COMICS_DIR: String = "res://assets/comics"
const CHALLENGE_COMICS_DIR: String = "res://assets/comics/challenges"
const UFO_COMICS_DIR: String = "res://assets/comics/ufos"
const SITUATIONS_DIR: String = "res://assets/comics/situations"
const OVERRIDES_DIR: String = "res://assets/comics/overrides"
const SKILL_STYLES: Array[String] = ["combat", "sniper", "agile", "tech", "diplomacy"]
const INTERCEPTION_SKILL_STYLES: Array[String] = ["gunnery", "evasion", "systems"]

const TAG_TO_STYLE: Dictionary = {
	"parley": "diplomacy",
	"diplomacy": "diplomacy",
	"decode": "diplomacy",
	"snipe": "sniper",
	"precision": "sniper",
	"breach": "combat",
	"blitz": "combat",
	"heavy": "combat",
	"explosive": "combat",
	"cryo": "combat",
	"combat": "combat",
	"hack": "tech",
	"emp": "tech",
	"sabotage": "tech",
	"tactical": "tech",
	"disrupt": "tech",
	"agile": "agile",
	"bypass": "agile",
	"recon": "agile",
}

const ATTR_TO_STYLE: Dictionary = {
	"charm": "diplomacy",
	"aim": "sniper",
	"brawn": "combat",
	"tech": "tech",
	"tactics": "tech",
	"reflex": "agile",
}


static func resolve_skill_style(skill: Dictionary) -> String:
	var primary: String = str(skill.get("primary_attribute", "")).to_lower()
	var role_aff: String = str(skill.get("role_affinity", "")).to_lower()
	var tags: Array[String] = []
	for raw_t: Variant in skill.get("action_tags", []):
		tags.append(str(raw_t).to_lower())

	if primary == "charm" or _has_any(tags, ["parley", "diplomacy", "decode"]) or (role_aff == "envoy" and not _has_any(tags, ["combat", "breach", "heavy", "explosive"])):
		return "diplomacy"
	if primary == "aim" or _has_any(tags, ["snipe", "precision"]):
		return "sniper"
	if primary == "brawn" or _has_any(tags, ["breach", "blitz", "heavy", "explosive", "cryo", "combat"]):
		return "combat"
	if primary == "tech" or _has_any(tags, ["hack", "emp", "sabotage", "tactical"]):
		return "tech"
	if primary == "reflex" or _has_any(tags, ["agile", "bypass", "recon"]):
		return "agile"
	if _has_any(tags, ["disrupt"]):
		return "tech"
	return "combat"


static func get_priority_skill_styles_for_challenge(challenge: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for raw_pt: Variant in challenge.get("prominent_tags", []):
		var st_p: String = str(TAG_TO_STYLE.get(str(raw_pt).to_lower(), ""))
		if not st_p.is_empty() and not out.has(st_p):
			out.append(st_p)
	for raw_app: Variant in challenge.get("approaches", []):
		var app: Dictionary = raw_app as Dictionary
		for raw_gt: Variant in app.get("great_match_tags", []):
			var st_g: String = str(TAG_TO_STYLE.get(str(raw_gt).to_lower(), ""))
			if not st_g.is_empty() and not out.has(st_g):
				out.append(st_g)
		for raw_attr: Variant in app.get("accepted_attributes", []):
			var st_a: String = str(ATTR_TO_STYLE.get(str(raw_attr).to_lower(), ""))
			if not st_a.is_empty() and not out.has(st_a):
				out.append(st_a)
	if out.is_empty():
		out.append("combat")
	return out


static func resolve_panel(
	challenge: Dictionary,
	skill: Dictionary,
	outcome: Dictionary,
	_soldier: Dictionary = {}
) -> Dictionary:
	var success: bool = bool(outcome.get("success", false))
	var ko: bool = (not success) and bool(outcome.get("knocked_out_for_run", false))
	var tile_type: String = str(challenge.get("tile_type", ""))
	var challenge_id: String = str(challenge.get("id", ""))
	var skill_id: String = str(skill.get("id", ""))
	var skill_name: String = str(skill.get("name", ""))
	var skill_style: String = resolve_skill_style(skill)
	var suffix: String = "success" if success else "fail"
	var outcome_key: String = "ko" if ko else suffix

	var panel_id: String = ""
	var accent_color: String = "success" if success else "fail"
	var burst_key: String = ""

	if ko:
		panel_id = "soldier_ko"
		accent_color = "ko"
		burst_key = "comic.burst.ko"
	elif tile_type == "objective":
		panel_id = "objective_" + suffix
		accent_color = "objective" if success else "fail"
		burst_key = "comic.burst.objective_success" if success else "comic.burst.objective_fail"
	elif tile_type == "loot_cache":
		panel_id = "loot_" + suffix
		burst_key = "comic.burst.loot_success" if success else "comic.burst.loot_fail"
	else:
		panel_id = "%s_%s" % [skill_style, suffix]
		burst_key = "comic.burst.%s" % panel_id

	# 3-tier asset cascade:
	# 1. Exact match: challenges/<challenge_id>/<skill_style>_<success|fail>.png (or ko.png)
	# 2. Challenge override: overrides/<challenge_id>_<success|fail>.png
	# 3. Generic 4-panel archetype fallback: <panel_id>.png
	var strip_path: String = COMICS_DIR.path_join(panel_id + ".png")
	var texture_path: String = strip_path
	var match_precision: String = "archetype_fallback"

	if ko:
		if not challenge_id.is_empty():
			var ko_ch_path: String = CHALLENGE_COMICS_DIR.path_join("%s/ko.png" % challenge_id)
			if _asset_exists(ko_ch_path):
				texture_path = ko_ch_path
				match_precision = "exact_challenge_skill"
		if match_precision != "exact_challenge_skill" and _asset_exists(COMICS_DIR.path_join("soldier_ko.png")):
			texture_path = COMICS_DIR.path_join("soldier_ko.png")
	else:
		if not challenge_id.is_empty():
			var exact_path: String = CHALLENGE_COMICS_DIR.path_join("%s/%s_%s.png" % [challenge_id, skill_style, suffix])
			var override_path: String = OVERRIDES_DIR.path_join("%s_%s.png" % [challenge_id, suffix])
			if _asset_exists(exact_path):
				texture_path = exact_path
				match_precision = "exact_challenge_skill"
			elif _asset_exists(override_path):
				texture_path = override_path
				match_precision = "challenge_override"

	return {
		"challenge_id": challenge_id,
		"skill_id": skill_id,
		"skill_name": skill_name,
		"skill_style": skill_style,
		"outcome_key": outcome_key,
		"match_precision": match_precision,
		"panel_id": panel_id,
		"vo_cue_id": "comic_" + panel_id,
		"texture_path": texture_path,
		"strip_texture_path": strip_path,
		"is_four_panel": AssetLibrary.is_four_panel_comic(texture_path) or AssetLibrary.is_four_panel_comic(strip_path),
		"burst_key": burst_key,
		"caption_key": "comic.caption." + panel_id,
		"accent_color": accent_color,
	}


static func resolve_situation_comic(challenge: Dictionary, tile_data: Dictionary = {}) -> Dictionary:
	var challenge_id: String = str(challenge.get("id", ""))
	var tile_type: String = str(tile_data.get("tile_type", challenge.get("tile_type", "open_terrain")))
	if tile_type.is_empty():
		tile_type = "open_terrain"

	var texture_path: String = ""
	if not challenge_id.is_empty():
		var matrix_sit: String = CHALLENGE_COMICS_DIR.path_join("%s/situation.png" % challenge_id)
		if _asset_exists(matrix_sit):
			texture_path = matrix_sit
	if texture_path.is_empty() and not challenge_id.is_empty():
		var per_ch: String = SITUATIONS_DIR.path_join(challenge_id + ".png")
		if _asset_exists(per_ch):
			texture_path = per_ch
	if texture_path.is_empty():
		var tile_fb: String = SITUATIONS_DIR.path_join("tile_%s.png" % tile_type)
		if _asset_exists(tile_fb):
			texture_path = tile_fb
	if texture_path.is_empty() and not challenge_id.is_empty():
		var legacy_ch: String = CHALLENGE_COMICS_DIR.path_join(challenge_id + ".png")
		if _asset_exists(legacy_ch):
			texture_path = legacy_ch

	var failed_attempts: int = int(tile_data.get("failed_attempts", 0))
	var ptags: Array = []
	for raw_t: Variant in challenge.get("prominent_tags", []):
		ptags.append(str(raw_t))

	return {
		"comic_mode": "situation",
		"challenge_id": challenge_id,
		"challenge_name": str(challenge.get("name", "")),
		"challenge_desc": str(challenge.get("description", "")),
		"tile_type": tile_type,
		"texture_path": texture_path,
		"is_four_panel": AssetLibrary.is_four_panel_comic(texture_path),
		"title_key": "challenge.%s.name" % challenge_id,
		"burst_key": "comic.situation.burst." + tile_type,
		"caption_key": "comic.situation.caption." + tile_type,
		"accent_color": "objective" if tile_type == "objective" else "ko",
		"fail_damage": int(challenge.get("fail_hp_damage", 2)),
		"tier": int(challenge.get("tier", 1)),
		"prominent_tags": ptags,
		"analyzed_bonus_active": failed_attempts > 0,
		"failed_attempts": failed_attempts,
	}


static func resolve_pilot_skill_style(skill: Dictionary) -> String:
	var attr: String = str(skill.get("attribute", "")).to_lower()
	if INTERCEPTION_SKILL_STYLES.has(attr):
		return attr
	var ctags: Array[String] = []
	for raw_t: Variant in skill.get("counter_tags", []):
		ctags.append(str(raw_t).to_lower())
	if _has_any(ctags, ["emp_disable", "counter_jam", "precision_strike"]):
		return "systems"
	if _has_any(ctags, ["evasive_lock"]):
		return "evasion"
	return "gunnery"


static func resolve_interception_situation_comic(ufo: Dictionary) -> Dictionary:
	var ufo_type: String = str(ufo.get("ufo_type", "scout_saucer")).strip_edges()
	if ufo_type.is_empty():
		ufo_type = "scout_saucer"
	var ufo_class_id: String = str(ufo.get("ufo_class_id", "ufo_scout"))
	var goal_id: String = str(ufo.get("goal", "scout"))
	var tier: int = int(ufo.get("tier", 1))

	var texture_path: String = ""
	var exact_sit: String = UFO_COMICS_DIR.path_join("%s/situation.png" % ufo_type)
	var ufo_thumb: String = UFO_COMICS_DIR.path_join("%s.png" % ufo_type)
	var tile_fb: String = SITUATIONS_DIR.path_join("tile_alien_guard.png")
	if _asset_exists(exact_sit):
		texture_path = exact_sit
	elif _asset_exists(ufo_thumb):
		texture_path = ufo_thumb
	else:
		texture_path = tile_fb

	return {
		"comic_mode": "situation",
		"is_interception": true,
		"ufo_type": ufo_type,
		"ufo_class_id": ufo_class_id,
		"goal": goal_id,
		"tier": tier,
		"texture_path": texture_path,
		"is_four_panel": AssetLibrary.is_four_panel_comic(texture_path),
		"burst_key": "comic.burst.intercept_engage",
		"caption_key": "comic.situation.caption.interception",
		"accent_color": "ko",
	}


static func resolve_interception_panel(ufo: Dictionary, outcome: Dictionary = {}, skill: Dictionary = {}) -> Dictionary:
	var ufo_type: String = str(ufo.get("ufo_type", "scout_saucer")).strip_edges()
	if ufo_type.is_empty():
		ufo_type = "scout_saucer"
	var out_type: String = str(outcome.get("outcome_type", ""))
	var pilot_ko: bool = bool(outcome.get("pilot_knocked_out_for_run", false))
	var skill_id: String = str(skill.get("id", ""))
	var skill_name: String = str(skill.get("name", ""))
	var skill_style: String = resolve_pilot_skill_style(skill)

	var panel_id: String = "intercept_engage"
	var outcome_key: String = "engage"
	var accent_color: String = "ko"
	var burst_key: String = "comic.burst.intercept_engage"
	var caption_key: String = "comic.situation.caption.interception"
	var vo_cue_id: String = "comic_combat_success"
	var strip_fallback_id: String = "combat_success"

	if out_type == "crash_landed":
		panel_id = "intercept_crash"
		outcome_key = "crash"
		accent_color = "objective"
		burst_key = "comic.burst.intercept_crash"
		caption_key = "comic.caption.intercept_crash"
		vo_cue_id = "comic_objective_success"
		strip_fallback_id = "objective_success"
	elif out_type == "destroyed":
		panel_id = "intercept_destroy"
		outcome_key = "destroy"
		accent_color = "success"
		burst_key = "comic.burst.intercept_destroy"
		caption_key = "comic.caption.intercept_destroy"
		if skill_style == "gunnery":
			vo_cue_id = "comic_sniper_success"
			strip_fallback_id = "sniper_success"
		elif skill_style == "systems":
			vo_cue_id = "comic_tech_success"
			strip_fallback_id = "tech_success"
		else:
			vo_cue_id = "comic_combat_success"
			strip_fallback_id = "combat_success"
	elif out_type == "failed" and pilot_ko:
		panel_id = "intercept_ko"
		outcome_key = "ko"
		accent_color = "fail"
		burst_key = "comic.burst.intercept_ko"
		caption_key = "comic.caption.intercept_ko"
		vo_cue_id = "comic_soldier_ko"
		strip_fallback_id = "soldier_ko"
	elif out_type == "failed":
		panel_id = "intercept_fail"
		outcome_key = "fail"
		accent_color = "fail"
		burst_key = "comic.burst.intercept_fail"
		caption_key = "comic.caption.intercept_fail"
		if skill_style == "evasion":
			vo_cue_id = "comic_agile_fail"
			strip_fallback_id = "agile_fail"
		elif skill_style == "systems":
			vo_cue_id = "comic_tech_fail"
			strip_fallback_id = "tech_fail"
		else:
			vo_cue_id = "comic_combat_fail"
			strip_fallback_id = "combat_fail"

	var strip_path: String = COMICS_DIR.path_join(strip_fallback_id + ".png")
	var ufo_thumb_path: String = UFO_COMICS_DIR.path_join(ufo_type + ".png")
	var texture_path: String = ufo_thumb_path
	var match_precision: String = "archetype_fallback"

	# Engage preview state keeps legacy <= 320x320 UFO thumbnail intact
	if out_type != "":
		var exact_candidates: Array[String] = []
		if outcome_key == "ko":
			exact_candidates.append(UFO_COMICS_DIR.path_join("%s/ko.png" % ufo_type))
			exact_candidates.append(UFO_COMICS_DIR.path_join("%s/%s_fail.png" % [ufo_type, skill_style]))
		else:
			exact_candidates.append(UFO_COMICS_DIR.path_join("%s/%s_%s.png" % [ufo_type, skill_style, outcome_key]))
		var override_path: String = OVERRIDES_DIR.path_join("ufo_%s_%s.png" % [ufo_type, outcome_key])
		var found_exact: bool = false
		for cand: String in exact_candidates:
			if _asset_exists(cand):
				texture_path = cand
				match_precision = "exact_ufo_skill"
				found_exact = true
				break
		if not found_exact and _asset_exists(override_path):
			texture_path = override_path
			match_precision = "ufo_override"

	return {
		"panel_id": panel_id,
		"ufo_type": ufo_type,
		"skill_id": skill_id,
		"skill_name": skill_name,
		"skill_style": skill_style,
		"outcome_key": outcome_key,
		"match_precision": match_precision,
		"vo_cue_id": vo_cue_id,
		"texture_path": texture_path,
		"strip_texture_path": strip_path,
		"is_four_panel": AssetLibrary.is_four_panel_comic(texture_path) or AssetLibrary.is_four_panel_comic(strip_path),
		"burst_key": burst_key,
		"caption_key": caption_key,
		"accent_color": accent_color,
	}


static func _asset_exists(res_path: String) -> bool:
	if ResourceLoader.exists(res_path):
		return true
	return not OS.has_feature("standalone") and FileAccess.file_exists(res_path)


static func _pick_skill_archetype(skill: Dictionary) -> String:
	var primary: String = str(skill.get("primary_attribute", "")).to_lower()
	var tags: Array[String] = []
	for raw_t: Variant in skill.get("action_tags", []):
		tags.append(str(raw_t).to_lower())

	if primary == "charm" or _has_any(tags, ["parley", "diplomacy", "decode"]):
		return "diplomacy"
	if primary == "tech" or _has_any(tags, ["hack", "emp", "sabotage", "disrupt"]):
		return "tech"
	if _has_any(tags, ["snipe", "precision"]) or primary == "aim":
		return "sniper"
	if _has_any(tags, ["agile", "bypass", "recon"]) or (primary == "reflex" and not _has_any(tags, ["combat", "breach", "snipe"])):
		return "agile"
	return "combat"


static func _has_any(haystack: Array[String], needles: Array[String]) -> bool:
	for n: String in needles:
		if haystack.has(n):
			return true
	return false


## Multi-layer fast-play / QA skip resolver.
## Returns true when comics should be skipped automatically.
static func should_skip_comics(settings: Dictionary = {}, ignore_headless: bool = false) -> bool:
	if not bool(settings.get("show_challenge_comics", true)):
		return true

	var env_val: String = OS.get_environment("STAR_SQUAD_SKIP_COMICS").strip_edges().to_lower()
	if env_val in ["1", "true", "yes"]:
		return true

	if OS.get_cmdline_user_args().has("--skip-comics") or OS.get_cmdline_args().has("--skip-comics"):
		return true

	if not ignore_headless and DisplayServer.get_name().to_lower() == "headless":
		return true

	return false
