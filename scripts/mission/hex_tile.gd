# res://scripts/mission/hex_tile.gd
# Full-bleed pointy-top hexagonal tile Control with exact HexMath hit-testing
# and ShaderMaterial-driven seamless transitions between neighboring hexes (GDD v1.2).
class_name HexTile
extends Control

signal tile_selected(coords: Vector2i)

enum TileState {
	HIDDEN = 0,
	REVEALED = 1,
	CLEARED = 2,
}

const HEX_SHADER: Shader = preload("res://shaders/hex_tile.gdshader")

const TILE_TINTS: Dictionary = {
	"open_terrain": Color(0.95, 1.05, 0.95),
	"alien_guard": Color(1.06, 0.92, 0.92),
	"alien_tech": Color(0.92, 1.02, 1.08),
	"contact_zone": Color(1.02, 0.94, 1.08),
	"loot_cache": Color(1.06, 1.04, 0.88),
	"objective": Color(1.08, 0.96, 1.08),
	"start": Color(0.95, 1.05, 0.98),
}

var coords: Vector2i = Vector2i.ZERO
var tile_type: String = "open_terrain"
var state: TileState = TileState.HIDDEN
var challenge: Dictionary = {}
var failed_attempts: int = 0
var disabled: bool = false

var _radius: float = 56.0
var _is_hovered: bool = false
var _is_selected: bool = false
var _neighbor_mask: int = 0
var _shader_rect: TextureRect
var _shader_mat: ShaderMaterial
static var _white_tex: ImageTexture = null
var _badge_vbox: VBoxContainer
var _top_badge: Label
var _bottom_badge: Label
var _ui_built: bool = false


func _ready() -> void:
	_ensure_ui()
	_refresh_visuals()


func _ensure_ui() -> void:
	if _ui_built:
		return
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)

	if _white_tex == null:
		var img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
		img.fill(Color.WHITE)
		_white_tex = ImageTexture.create_from_image(img)

	_shader_rect = TextureRect.new()
	_shader_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shader_rect.texture = _white_tex
	_shader_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_shader_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_shader_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_shader_mat = ShaderMaterial.new()
	_shader_mat.shader = HEX_SHADER
	_shader_rect.material = _shader_mat
	add_child(_shader_rect)

	var ground_tex: Texture2D = AssetLibrary.get_hex_ground_texture()
	var fog_tex: Texture2D = AssetLibrary.get_hex_fog_texture()
	_shader_mat.set_shader_parameter("has_base_ground", ground_tex != null)
	if ground_tex != null:
		_shader_mat.set_shader_parameter("base_ground_tex", ground_tex)
	_shader_mat.set_shader_parameter("has_fog_tex", fog_tex != null)
	if fog_tex != null:
		_shader_mat.set_shader_parameter("fog_tex", fog_tex)

	_badge_vbox = VBoxContainer.new()
	_badge_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_badge_vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	_badge_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_badge_vbox.add_theme_constant_override("separation", 4)
	add_child(_badge_vbox)

	_top_badge = _make_badge_label(14, Color(1.0, 0.85, 0.35))
	_bottom_badge = _make_badge_label(13, Color(0.95, 0.98, 1.0))
	_badge_vbox.add_child(_top_badge)
	_badge_vbox.add_child(_bottom_badge)

	_ui_built = true


func _make_badge_label(font_size: int, font_col: Color) -> Label:
	var lbl := Label.new()
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", font_col)
	lbl.add_theme_color_override("font_outline_color", Color(0.063, 0.098, 0.157, 1.0))
	lbl.add_theme_constant_override("outline_size", 4)
	return lbl


func _has_point(point: Vector2) -> bool:
	return HexMath.is_point_in_hex(point, size * 0.5, _radius)


func _gui_input(event: InputEvent) -> void:
	if disabled:
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed and state == TileState.REVEALED:
			tile_selected.emit(coords)
			accept_event()


func setup_tile(
	p_coords: Vector2i,
	p_type: String,
	p_state: TileState,
	p_challenge: Dictionary = {},
	p_failed_attempts: int = 0
) -> void:
	_ensure_ui()
	coords = p_coords
	tile_type = p_type
	state = p_state
	challenge = p_challenge
	failed_attempts = p_failed_attempts
	disabled = (state != TileState.REVEALED)
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if state == TileState.REVEALED else Control.CURSOR_ARROW
	_refresh_visuals()


func set_hex_radius(radius: float, world_offset: Vector2, board_uv_scale: float) -> void:
	_ensure_ui()
	_radius = radius
	var hex_size := Vector2(HexMath.SQRT3 * radius, 2.0 * radius)
	custom_minimum_size = hex_size
	size = hex_size
	_shader_mat.set_shader_parameter("tile_world_offset", world_offset)
	_shader_mat.set_shader_parameter("tile_pixel_size", hex_size)
	_shader_mat.set_shader_parameter("board_uv_scale", board_uv_scale)


func set_tile_state(new_state: TileState) -> void:
	state = new_state
	disabled = (state != TileState.REVEALED)
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if state == TileState.REVEALED else Control.CURSOR_ARROW
	if state != TileState.REVEALED:
		_is_selected = false
	_refresh_visuals()


func set_failed_attempts(count: int) -> void:
	failed_attempts = count
	_refresh_visuals()


func set_selected(selected: bool) -> void:
	_is_selected = selected
	_refresh_visuals()


func set_neighbor_revealed_mask(mask: int) -> void:
	_ensure_ui()
	_neighbor_mask = mask
	_shader_mat.set_shader_parameter("neighbor_revealed_mask", mask)


func _on_mouse_entered() -> void:
	_is_hovered = true
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("is_hovered", 1.0)


func _on_mouse_exited() -> void:
	_is_hovered = false
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("is_hovered", 0.0)


func _refresh_visuals() -> void:
	if not _ui_built:
		return

	_shader_mat.set_shader_parameter("tile_state", int(state))
	_shader_mat.set_shader_parameter("is_hovered", 1.0 if _is_hovered else 0.0)
	_shader_mat.set_shader_parameter("is_selected", 1.0 if _is_selected else 0.0)
	_shader_mat.set_shader_parameter("state_tint", TILE_TINTS.get(tile_type, Color(1.0, 1.0, 1.0)))

	var tex_key: String = "cleared" if state == TileState.CLEARED else tile_type
	var tex: Texture2D = AssetLibrary.get_hex_tile_texture(tex_key)
	_shader_mat.set_shader_parameter("has_tile_tex", tex != null)
	if tex != null:
		_shader_mat.set_shader_parameter("tile_tex", tex)

	_top_badge.text = ""
	_bottom_badge.text = ""

	match state:
		TileState.HIDDEN:
			_top_badge.text = _t("tile.badge.fog", {}, "tile_badge")
			_top_badge.add_theme_color_override("font_color", Color(0.32, 0.72, 0.92, 0.85))
			tooltip_text = _t("tile.tooltip.hidden", {"x": coords.x, "y": coords.y})
		TileState.CLEARED:
			_bottom_badge.text = _t("tile.badge.start", {}, "tile_badge") if tile_type == "start" else _t("tile.badge.ok", {}, "tile_badge")
			_bottom_badge.add_theme_color_override("font_color", Color(0.478, 0.898, 0.510))
			tooltip_text = _t("tile.tooltip.cleared", {"x": coords.x, "y": coords.y})
		TileState.REVEALED:
			if tile_type == "objective":
				_top_badge.text = _t("tile.badge.objective", {}, "tile_badge")
				_top_badge.add_theme_color_override("font_color", Color(1.0, 0.45, 0.95))
			elif failed_attempts > 0:
				_top_badge.text = _t("tile.badge.analyzed", {"bonus": failed_attempts * 10}, "badge")
				_top_badge.add_theme_color_override("font_color", Color(1.0, 0.82, 0.35))
			_bottom_badge.text = _t("tile.badge." + tile_type, {}, "tile_badge")
			_bottom_badge.add_theme_color_override("font_color", Color(0.95, 0.98, 1.0))
			var ch_name: String = str(challenge.get("name", ""))
			tooltip_text = _t("tile.tooltip.revealed", {"name": ch_name, "x": coords.x, "y": coords.y}) if not ch_name.is_empty() else _t("tile.tooltip.cleared", {"x": coords.x, "y": coords.y})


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
