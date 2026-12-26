# res://scripts/ui/asset_library.gd
# Lightweight texture lookup helper for Project Star Squad 2D art assets.
# Always validates ResourceLoader.exists() and returns null/fallback safely if a texture is missing.
class_name AssetLibrary
extends RefCounted

const ROLE_COLORS: Dictionary = {
	"assault": Color("#E63946"),
	"sniper": Color("#3A86FF"),
	"tech": Color("#00D4FF"),
	"envoy": Color("#9B5DE5"),
}

const ROLE_PORTRAIT_PATHS: Dictionary = {
	"assault": "res://assets/portraits/assault.png",
	"sniper": "res://assets/portraits/sniper.png",
	"tech": "res://assets/portraits/tech.png",
	"envoy": "res://assets/portraits/envoy.png",
}

const PILOT_PORTRAIT_DIR: String = "res://assets/portraits"

const TILE_TEXTURE_PATHS: Dictionary = {
	"fog": "res://assets/tiles/fog.png",
	"cleared": "res://assets/tiles/cleared.png",
	"start": "res://assets/tiles/cleared.png",
	"open_terrain": "res://assets/tiles/open_terrain.png",
	"alien_guard": "res://assets/tiles/alien_guard.png",
	"alien_tech": "res://assets/tiles/alien_tech.png",
	"contact_zone": "res://assets/tiles/contact_zone.png",
	"loot_cache": "res://assets/tiles/loot_cache.png",
	"objective": "res://assets/tiles/objective.png",
}

const HEX_TILE_DIR: String = "res://assets/tiles/hex"
const GEOSCAPE_ICON_DIR: String = "res://assets/geoscape"

# Ordered fallback chains so newly generated alien portraits automatically take precedence
# while existing portraits keep every challenge crisp until remaining art is added.
const CHALLENGE_PORTRAIT_CHAINS: Dictionary = {
	"zippy_ambush_drone": ["res://assets/aliens/hover_drone.png"],
	"zapper_sentry_turret": ["res://assets/aliens/laser_turret.png", "res://assets/aliens/hover_drone.png"],
	"auto_repair_spider": ["res://assets/aliens/repair_bot.png", "res://assets/aliens/hover_drone.png"],
	"bug_eyed_patrol": ["res://assets/aliens/alien_trooper.png"],
	"bubble_shield_brute": ["res://assets/aliens/shield_brute.png"],
	"star_knight_vanguard": ["res://assets/aliens/star_knight.png", "res://assets/aliens/shield_brute.png"],
	"curious_alien_botanist": ["res://assets/aliens/alien_botanist.png", "res://assets/aliens/alien_envoy.png"],
	"grumpy_alien_envoy": ["res://assets/aliens/alien_envoy.png"],
	"ufo_bridge_core": ["res://assets/aliens/mothership_core.png", "res://assets/tiles/hex/objective.png"],
	"mothership_core": ["res://assets/aliens/mothership_core.png", "res://assets/tiles/hex/objective.png"],
}

const RESOURCE_ICON_DIR: String = "res://assets/icons/resources"
const SKILL_ICON_DIR: String = "res://assets/icons/skills"
const GEAR_ICON_DIR: String = "res://assets/icons/gear"
const TECH_ICON_DIR: String = "res://assets/icons/tech"
const BUILDING_ICON_DIR: String = "res://assets/icons/buildings"
const COMIC_MANIFEST_PATH: String = "res://assets/comics/comic_manifest.json"

static var _cache: Dictionary = {}
static var _comic_manifest: Dictionary = {}
static var _comic_manifest_loaded: bool = false


static func get_role_color(role_id: String) -> Color:
	return ROLE_COLORS.get(role_id, Color(0.0, 0.831, 1.0)) as Color


static func get_role_portrait(role_id: String) -> Texture2D:
	var path: String = str(ROLE_PORTRAIT_PATHS.get(role_id, ""))
	if path.is_empty():
		return null
	return _load_texture(path)


static func get_pilot_portrait(pilot_id: String) -> Texture2D:
	if not pilot_id.is_empty():
		var custom_path: String = PILOT_PORTRAIT_DIR.path_join("pilot_" + pilot_id + ".png")
		var tex: Texture2D = _load_texture(custom_path)
		if tex != null:
			return tex
	return get_role_portrait("sniper")


static func get_tile_texture(tile_key: String) -> Texture2D:
	var path: String = str(TILE_TEXTURE_PATHS.get(tile_key, ""))
	if path.is_empty():
		return null
	return _load_texture(path)


static func get_hex_tile_texture(tile_key: String) -> Texture2D:
	var lookup_key: String = "cleared" if tile_key == "start" else tile_key
	var hex_path: String = HEX_TILE_DIR.path_join(lookup_key + ".png")
	var tex: Texture2D = _load_texture(hex_path)
	if tex != null:
		return tex
	return get_tile_texture(tile_key)


static func get_hex_ground_texture() -> Texture2D:
	return _load_texture(HEX_TILE_DIR.path_join("ground_seamless.png"))


static func get_hex_fog_texture() -> Texture2D:
	return _load_texture(HEX_TILE_DIR.path_join("fog_seamless.png"))


static func get_geoscape_icon(icon_id: String) -> Texture2D:
	if icon_id.is_empty():
		return null
	return _load_texture(GEOSCAPE_ICON_DIR.path_join(icon_id + ".png"))


static func get_interceptor_icon(hull_id: String) -> Texture2D:
	var icon_map: Dictionary = {
		"sky_dart_mk1": "interceptor_sky_dart",
		"swift_falcon": "interceptor_swift_falcon",
		"titan_gunship": "interceptor_titan_gunship",
		"phantom_jammer": "interceptor_phantom_jammer",
		"star_phoenix": "interceptor_star_phoenix",
	}
	var icon_name: String = str(icon_map.get(hull_id, "interceptor_sky_dart"))
	var tex: Texture2D = get_geoscape_icon(icon_name)
	if tex != null:
		return tex
	return get_geoscape_icon("interceptor_sky_dart")


static func get_ufo_icon(ufo_class_id: String) -> Texture2D:
	var icon_map: Dictionary = {
		"ufo_scout": "ufo_scout",
		"ufo_harvester": "ufo_harvester",
		"ufo_raider": "ufo_raider",
		"ufo_battleship": "ufo_battleship",
	}
	var icon_name: String = str(icon_map.get(ufo_class_id, ufo_class_id))
	var tex: Texture2D = get_geoscape_icon(icon_name)
	if tex != null:
		return tex
	var comic_map: Dictionary = {
		"ufo_scout": "res://assets/comics/ufos/scout_saucer.png",
		"ufo_harvester": "res://assets/comics/ufos/harvester_barge.png",
		"ufo_raider": "res://assets/comics/ufos/raider_corvette.png",
		"ufo_battleship": "res://assets/comics/ufos/dreadnought_carrier.png",
	}
	return _load_texture(str(comic_map.get(ufo_class_id, "res://assets/comics/ufos/scout_saucer.png")))


static func get_challenge_portrait(challenge_id: String, fallback_tile_type: String = "") -> Texture2D:
	if not challenge_id.is_empty():
		var comic_path: String = "res://assets/comics/challenges/%s.png" % challenge_id
		var comic_tex: Texture2D = _load_texture(comic_path)
		if comic_tex != null:
			return comic_tex
	if CHALLENGE_PORTRAIT_CHAINS.has(challenge_id):
		var chain: Array = CHALLENGE_PORTRAIT_CHAINS[challenge_id] as Array
		for p: Variant in chain:
			var alien_tex: Texture2D = _load_texture(str(p))
			if alien_tex != null:
				return alien_tex
	if not fallback_tile_type.is_empty():
		return get_hex_tile_texture(fallback_tile_type)
	return null


static func get_resource_icon(resource_id: String) -> Texture2D:
	if resource_id.is_empty():
		return null
	return _load_texture(RESOURCE_ICON_DIR.path_join(resource_id + ".png"))


static func get_skill_icon(skill_id: String) -> Texture2D:
	if skill_id.is_empty():
		return null
	var tex: Texture2D = _load_texture(SKILL_ICON_DIR.path_join(skill_id + ".png"))
	if tex != null:
		return tex
	var fallback_map: Dictionary = {
		"concussion_grenade": "plasma_grenade",
		"holo_decoy": "tactical_scan",
		"seismic_slam": "power_breach",
	}
	var fb: String = str(fallback_map.get(skill_id, ""))
	if not fb.is_empty():
		return _load_texture(SKILL_ICON_DIR.path_join(fb + ".png"))
	return null


static func get_technology_icon(tech_id: String) -> Texture2D:
	if not tech_id.is_empty():
		var tex: Texture2D = _load_texture(TECH_ICON_DIR.path_join(tech_id + ".png"))
		if tex != null:
			return tex
	return get_resource_icon("plasma_core")


static func get_building_icon(facility_id: String) -> Texture2D:
	if not facility_id.is_empty():
		var tex: Texture2D = _load_texture(BUILDING_ICON_DIR.path_join(facility_id + ".png"))
		if tex != null:
			return tex
	return get_resource_icon("steelite")


static func get_comic_panel_texture(texture_path: String) -> Texture2D:
	if texture_path.is_empty():
		return null
	return _load_texture(texture_path)


static func get_comic_panel_rects(texture_path: String) -> Array[Rect2]:
	var out: Array[Rect2] = []
	if texture_path.is_empty():
		return out
	_ensure_comic_manifest_loaded()
	var entries: Dictionary = _comic_manifest.get("entries", {}) as Dictionary
	if not entries.has(texture_path):
		return out
	var meta: Dictionary = entries[texture_path] as Dictionary
	if str(meta.get("layout", "")) != "four_panel_2x2":
		return out
	var raw_rects: Array = meta.get("panel_rects", []) as Array
	if raw_rects.size() != 4:
		return out
	for item: Variant in raw_rects:
		if typeof(item) == TYPE_ARRAY and (item as Array).size() == 4:
			var arr: Array = item as Array
			out.append(Rect2(float(arr[0]), float(arr[1]), float(arr[2]), float(arr[3])))
	return out if out.size() == 4 else []


static func is_four_panel_comic(texture_path: String) -> bool:
	return get_comic_panel_rects(texture_path).size() == 4


static func reload_comic_manifest() -> void:
	_ensure_comic_manifest_loaded(true)


static func _ensure_comic_manifest_loaded(force_reload: bool = false) -> void:
	if _comic_manifest_loaded and not force_reload:
		return
	_comic_manifest_loaded = true
	_comic_manifest = {}
	if not FileAccess.file_exists(COMIC_MANIFEST_PATH):
		return
	var f: FileAccess = FileAccess.open(COMIC_MANIFEST_PATH, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) == TYPE_DICTIONARY:
		_comic_manifest = parsed as Dictionary


static func get_manufacturable_icon(manuf_id: String, manuf_def: Dictionary = {}) -> Texture2D:
	var cat: String = str(manuf_def.get("category", ""))
	var stats: Dictionary = manuf_def.get("stats", {}) as Dictionary
	if cat == "material":
		var yields_res: String = str(stats.get("yields_resource", ""))
		var r_tex: Texture2D = get_resource_icon(yields_res)
		if r_tex != null:
			return r_tex
	if not manuf_id.is_empty():
		var custom_tex: Texture2D = _load_texture(GEAR_ICON_DIR.path_join(manuf_id + ".png"))
		if custom_tex != null:
			return custom_tex
	if cat == "consumable":
		var linked_id: String = str(stats.get("linked_skill_id", stats.get("linked_pilot_skill_id", "")))
		var sk_tex: Texture2D = get_skill_icon(linked_id)
		if sk_tex != null:
			return sk_tex
	if cat == "weapon":
		var tags: Array = stats.get("applies_to_tags", []) as Array
		if tags.has("parley") or tags.has("diplomacy"):
			return get_skill_icon("friendly_wave")
		if tags.has("hack") or tags.has("emp"):
			return get_skill_icon("quick_hack")
		if tags.has("snipe") or tags.has("precision"):
			return get_skill_icon("pinpoint_shot")
		return get_skill_icon("power_breach")
	if cat == "armor":
		var tags: Array = stats.get("applies_to_tags", []) as Array
		if tags.has("parley") or tags.has("diplomacy"):
			return get_resource_icon("star_crystal")
		if tags.has("hack") or tags.has("emp"):
			return get_resource_icon("volt_cells")
		if int(stats.get("max_hp_bonus", 0)) >= 6:
			return get_resource_icon("xeno_shell")
		return get_resource_icon("titan_alloy")
	if cat == "fighter_upgrade":
		return get_resource_icon("plasma_core")
	if cat == "craft":
		if bool(stats.get("is_transport", false)):
			var tr_tex: Texture2D = get_geoscape_icon("transport")
			if tr_tex != null:
				return tr_tex
			return get_interceptor_icon("sky_dart_mk1")
		var hull_id: String = str(stats.get("interceptor_hull_id", ""))
		if not hull_id.is_empty():
			return get_interceptor_icon(hull_id)
		return get_resource_icon("star_crystal")
	return get_resource_icon("steelite")


static func _load_texture(path: String) -> Texture2D:
	if _cache.has(path):
		return _cache[path] as Texture2D
	if not ResourceLoader.exists(path):
		return null
	var res: Resource = ResourceLoader.load(path)
	if res is Texture2D:
		_cache[path] = res
		return res as Texture2D
	return null
