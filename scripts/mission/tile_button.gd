# res://scripts/mission/tile_button.gd
# Reusable tactical grid tile button for Project Star Squad (GDD v1.1).
class_name TileButton
extends Button

signal tile_selected(coords: Vector2i)

enum TileState {
	HIDDEN,
	REVEALED,
	CLEARED,
}

const TILE_BADGE_KEYS: Dictionary = {
	"start": "tile.badge.start",
	"open_terrain": "tile.badge.open_terrain",
	"alien_guard": "tile.badge.alien_guard",
	"alien_tech": "tile.badge.alien_tech",
	"contact_zone": "tile.badge.contact_zone",
	"loot_cache": "tile.badge.loot_cache",
	"objective": "tile.badge.objective",
}

const TILE_TITLE_KEYS: Dictionary = {
	"start": "tile.title.start",
	"open_terrain": "tile.title.open_terrain",
	"alien_guard": "tile.title.alien_guard",
	"alien_tech": "tile.title.alien_tech",
	"contact_zone": "tile.title.contact_zone",
	"loot_cache": "tile.title.loot_cache",
	"objective": "tile.title.objective",
}

# Accent border colors aligned to docs/art_style_reference.png palette
const TILE_ACCENT_COLORS: Dictionary = {
	"start": Color(0.478, 0.898, 0.510),      # #7AE582
	"open_terrain": Color(0.478, 0.898, 0.510), # #7AE582
	"alien_guard": Color(0.902, 0.224, 0.275),  # #E63946
	"alien_tech": Color(0.000, 0.831, 1.000),   # #00D4FF
	"contact_zone": Color(0.608, 0.365, 0.898), # #9B5DE5
	"loot_cache": Color(1.000, 0.820, 0.400),   # #FFD166
	"objective": Color(0.878, 0.251, 0.984),    # #E040FB
}

const COLOR_BG_HIDDEN := Color(0.059, 0.114, 0.188)    # #0F1D30
const COLOR_BG_REVEALED := Color(0.102, 0.184, 0.294)  # #1A2F4B
const COLOR_BG_CLEARED := Color(0.078, 0.165, 0.220)
const COLOR_BORDER_HIDDEN := Color(0.165, 0.290, 0.435)
const COLOR_BORDER_CLEARED := Color(0.478, 0.898, 0.510, 0.72)
const COLOR_BORDER_SELECTED := Color(1.000, 0.820, 0.400) # #FFD166
const COLOR_BORDER_HOVER := Color(0.000, 0.831, 1.000)    # #00D4FF

var coords: Vector2i = Vector2i.ZERO
var tile_type: String = "open_terrain"
var state: TileState = TileState.HIDDEN
var challenge: Dictionary = {}
var failed_attempts: int = 0
var is_selected: bool = false

@onready var _tile_art: TextureRect = $ArtMargin/TileArt
@onready var _status_badge: Label = $OverlayMargin/OverlayVBox/TopRow/StatusBadge
@onready var _fallback_label: Label = $OverlayMargin/OverlayVBox/FallbackLabel
@onready var _analyzed_badge: Label = $OverlayMargin/OverlayVBox/AnalyzedBadge


func _ready() -> void:
	pressed.connect(_on_pressed)
	if Loc != null:
		Loc.locale_changed.connect(_on_locale_changed)
	_refresh_visuals()


func _exit_tree() -> void:
	if Loc != null and Loc.locale_changed.is_connected(_on_locale_changed):
		Loc.locale_changed.disconnect(_on_locale_changed)


func setup_tile(
	p_coords: Vector2i,
	p_tile_type: String,
	p_state: TileState,
	p_challenge: Dictionary = {},
	p_failed_attempts: int = 0
) -> void:
	coords = p_coords
	tile_type = p_tile_type
	state = p_state
	challenge = p_challenge
	failed_attempts = p_failed_attempts
	is_selected = false
	if is_node_ready():
		_refresh_visuals()


func set_tile_state(p_state: TileState) -> void:
	state = p_state
	if state != TileState.REVEALED:
		is_selected = false
	if is_node_ready():
		_refresh_visuals()


func set_failed_attempts(count: int) -> void:
	failed_attempts = maxi(0, count)
	if is_node_ready():
		_refresh_visuals()


func set_selected(selected: bool) -> void:
	is_selected = selected and state == TileState.REVEALED
	if is_node_ready():
		_refresh_visuals()


static func get_tile_badge_text(p_tile_type: String) -> String:
	var key: String = str(TILE_BADGE_KEYS.get(p_tile_type, "tile.badge.open_terrain"))
	return Loc.t(key, {}, "tile_badge")


static func get_tile_title_text(p_tile_type: String) -> String:
	var key: String = str(TILE_TITLE_KEYS.get(p_tile_type, "tile.title.open_terrain"))
	return Loc.t(key, {}, "tile_type")


func _on_pressed() -> void:
	if state == TileState.REVEALED:
		tile_selected.emit(coords)


func _on_locale_changed(_locale_code: String) -> void:
	if is_node_ready():
		_refresh_visuals()


func _refresh_visuals() -> void:
	var analyzed_bonus: int = GameData.retry_analyzed_bonus if GameData != null else 10

	match state:
		TileState.HIDDEN:
			disabled = true
			mouse_default_cursor_shape = Control.CURSOR_ARROW
			var fog_tex: Texture2D = AssetLibrary.get_tile_texture("fog")
			_tile_art.texture = fog_tex
			_tile_art.modulate = Color(0.82, 0.90, 1.0, 0.90)

			_status_badge.visible = false
			_analyzed_badge.visible = false
			_fallback_label.visible = (fog_tex == null)
			_fallback_label.text = Loc.t("tile.badge.fog", {}, "tile_badge")
			_fallback_label.add_theme_color_override("font_color", Color(0.56, 0.72, 0.88))

			tooltip_text = Loc.t("tile.tooltip.hidden", {"x": coords.x, "y": coords.y})
			_apply_button_styles(COLOR_BG_HIDDEN, COLOR_BORDER_HIDDEN, 1, false)

		TileState.REVEALED:
			disabled = false
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			var tile_tex: Texture2D = AssetLibrary.get_tile_texture(tile_type)
			_tile_art.texture = tile_tex
			_tile_art.modulate = Color(1.0, 1.0, 1.0, 1.0)

			var accent: Color = TILE_ACCENT_COLORS.get(tile_type, Color(0.0, 0.831, 1.0))
			var border_color: Color = COLOR_BORDER_SELECTED if is_selected else accent
			var border_width: int = 3 if is_selected else 2

			var badge_text: String = get_tile_badge_text(tile_type)
			if tile_type == "objective":
				_set_pill_badge(_status_badge, badge_text, Color(0.32, 0.08, 0.38, 0.92), Color(1.0, 0.88, 0.45))
			else:
				_set_pill_badge(_status_badge, badge_text, Color(0.06, 0.11, 0.19, 0.84), accent.lightened(0.28))
			_status_badge.visible = true

			var tile_title: String = get_tile_title_text(tile_type)
			_fallback_label.visible = (tile_tex == null)
			_fallback_label.text = tile_title
			_fallback_label.add_theme_color_override("font_color", Color(0.95, 0.98, 1.0))

			if failed_attempts > 0:
				_set_pill_badge(
					_analyzed_badge,
					Loc.t("tile.badge.analyzed", {"bonus": analyzed_bonus}, "badge"),
					Color(0.32, 0.22, 0.04, 0.92),
					Color(1.0, 0.90, 0.36)
				)
				_analyzed_badge.visible = true
			else:
				_analyzed_badge.visible = false

			var challenge_id: String = str(challenge.get("id", ""))
			var challenge_name: String = tile_title
			if not challenge_id.is_empty():
				challenge_name = Loc.data_str("challenge", challenge_id, "name", str(challenge.get("name", tile_title)))
			tooltip_text = Loc.t("tile.tooltip.revealed", {"name": challenge_name, "x": coords.x, "y": coords.y})
			var bg_tint: Color = COLOR_BG_REVEALED.lerp(accent, 0.14 if is_selected else 0.07)
			_apply_button_styles(bg_tint, border_color, border_width, true)

		TileState.CLEARED:
			disabled = true
			mouse_default_cursor_shape = Control.CURSOR_ARROW
			var cleared_tex: Texture2D = AssetLibrary.get_tile_texture("cleared")
			_tile_art.texture = cleared_tex
			_tile_art.modulate = Color(0.86, 0.96, 0.90, 0.85)

			var cleared_badge: String = Loc.t("tile.badge.ok", {}, "tile_badge")
			if tile_type == "start":
				cleared_badge = Loc.t("tile.badge.start", {}, "tile_badge")
			elif tile_type == "objective":
				cleared_badge = Loc.t("tile.badge.obj_ok", {}, "tile_badge")
			_set_pill_badge(_status_badge, cleared_badge, Color(0.06, 0.22, 0.14, 0.88), Color(0.478, 0.898, 0.510))
			_status_badge.visible = true

			_fallback_label.visible = (cleared_tex == null)
			_fallback_label.text = cleared_badge
			_fallback_label.add_theme_color_override("font_color", Color(0.75, 0.98, 0.82))
			_analyzed_badge.visible = false

			tooltip_text = Loc.t("tile.tooltip.cleared", {"x": coords.x, "y": coords.y})
			_apply_button_styles(COLOR_BG_CLEARED, COLOR_BORDER_CLEARED, 1, false)


func _set_pill_badge(label: Label, badge_text: String, bg_color: Color, font_color: Color) -> void:
	label.text = " %s " % badge_text
	label.add_theme_color_override("font_color", font_color)
	var pill := StyleBoxFlat.new()
	pill.bg_color = bg_color
	pill.corner_radius_top_left = 4
	pill.corner_radius_top_right = 4
	pill.corner_radius_bottom_left = 4
	pill.corner_radius_bottom_right = 4
	pill.content_margin_left = 3.0
	pill.content_margin_right = 3.0
	pill.content_margin_top = 1.0
	pill.content_margin_bottom = 1.0
	label.add_theme_stylebox_override("normal", pill)


func _apply_button_styles(bg_color: Color, border_color: Color, border_width: int, interactive: bool) -> void:
	var normal_box := _make_stylebox(bg_color, border_color, border_width)
	var hover_border: Color = COLOR_BORDER_SELECTED if is_selected else COLOR_BORDER_HOVER
	var hover_box := _make_stylebox(bg_color.lightened(0.10), hover_border, border_width + 1) if interactive else normal_box
	var pressed_box := _make_stylebox(bg_color.darkened(0.08), COLOR_BORDER_SELECTED, border_width + 1) if interactive else normal_box
	var disabled_box := _make_stylebox(bg_color, border_color, border_width)

	add_theme_stylebox_override("normal", normal_box)
	add_theme_stylebox_override("hover", hover_box)
	add_theme_stylebox_override("pressed", pressed_box)
	add_theme_stylebox_override("focus", hover_box)
	add_theme_stylebox_override("disabled", disabled_box)


func _make_stylebox(bg_color: Color, border_color: Color, border_width: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg_color
	box.border_color = border_color
	box.border_width_left = border_width
	box.border_width_top = border_width
	box.border_width_right = border_width
	box.border_width_bottom = border_width
	box.corner_radius_top_left = 8
	box.corner_radius_top_right = 8
	box.corner_radius_bottom_left = 8
	box.corner_radius_bottom_right = 8
	return box
