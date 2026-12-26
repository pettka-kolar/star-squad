# res://scripts/mission/hex_board.gd
# Full-bleed pointy-top odd-r hexagonal board layout container (GDD v1.2).
# Computes optimal hex radius to fill the center panel on resize, positions HexTile children
# with zero gaps, updates 6-bit seamless edge masks, and exposes hex centers for popups.
class_name HexBoard
extends Control

signal tile_selected(coords: Vector2i)

const HEX_TILE_SCENE: PackedScene = preload("res://scenes/mission/hex_tile.tscn")

var _cols: int = 5
var _rows: int = 5
var _hex_radius: float = 56.0
var _tiles: Dictionary = {} # Vector2i -> HexTile
var _tiles_data: Dictionary = {}
var _board_origin: Vector2 = Vector2.ZERO


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and not _tiles.is_empty():
		_layout_tiles()
	elif what == NOTIFICATION_VISIBILITY_CHANGED and is_visible_in_tree() and not _tiles.is_empty():
		call_deferred("_layout_tiles")


func build_grid(mission_grid: Dictionary) -> void:
	_clear_tiles()
	_cols = int(mission_grid.get("width", 5))
	_rows = int(mission_grid.get("height", 5))
	_tiles_data = mission_grid.get("tiles", {}) as Dictionary

	for y: int in range(_rows):
		for x: int in range(_cols):
			var coords := Vector2i(x, y)
			if not _tiles_data.has(coords):
				continue
			var td: Dictionary = _tiles_data[coords] as Dictionary
			var tile: HexTile = HEX_TILE_SCENE.instantiate() as HexTile
			add_child(tile)

			var initial_state: HexTile.TileState = HexTile.TileState.HIDDEN
			if bool(td.get("cleared", false)):
				initial_state = HexTile.TileState.CLEARED
			elif bool(td.get("revealed", false)):
				initial_state = HexTile.TileState.REVEALED

			tile.setup_tile(
				coords,
				str(td.get("tile_type", "open_terrain")),
				initial_state,
				td.get("challenge", {}) as Dictionary,
				int(td.get("failed_attempts", 0))
			)
			tile.tile_selected.connect(func(c: Vector2i) -> void: tile_selected.emit(c))
			_tiles[coords] = tile

	_layout_tiles()
	refresh_all_masks(_tiles_data)
	call_deferred("_layout_tiles")


func get_tile(coords: Vector2i) -> HexTile:
	return _tiles.get(coords, null) as HexTile


func get_all_tiles() -> Array[HexTile]:
	var out: Array[HexTile] = []
	for raw_k: Variant in _tiles:
		out.append(_tiles[raw_k] as HexTile)
	return out


func get_tile_global_center(coords: Vector2i) -> Vector2:
	var tile: HexTile = get_tile(coords)
	if tile == null:
		return global_position + (size * 0.5)
	return tile.global_position + (tile.size * 0.5)


func find_first_revealed_tile() -> HexTile:
	for y: int in range(_rows):
		for x: int in range(_cols):
			var t: HexTile = get_tile(Vector2i(x, y))
			if t != null and t.state == HexTile.TileState.REVEALED:
				return t
	return null


func refresh_all_masks(tiles_data: Dictionary) -> void:
	_tiles_data = tiles_data
	for raw_k: Variant in _tiles:
		var coords: Vector2i = raw_k as Vector2i
		var tile: HexTile = _tiles[coords] as HexTile
		tile.set_neighbor_revealed_mask(compute_neighbor_revealed_mask(coords, tiles_data))


func compute_neighbor_revealed_mask(coords: Vector2i, tiles_data: Dictionary) -> int:
	var mask: int = 0
	for dir_idx: int in range(6):
		var n_coords: Vector2i = HexMath.get_neighbor_in_dir(coords, dir_idx)
		if not tiles_data.has(n_coords):
			continue
		var nd: Dictionary = tiles_data[n_coords] as Dictionary
		if bool(nd.get("revealed", false)) or bool(nd.get("cleared", false)):
			mask |= (1 << dir_idx)
	return mask


func _layout_tiles() -> void:
	if _cols <= 0 or _rows <= 0:
		return
	var avail: Vector2 = size
	if avail.x < 64.0 or avail.y < 64.0:
		avail = Vector2(960.0, 640.0)

	var pad := Vector2(24.0, 20.0)
	var usable: Vector2 = (avail - pad * 2.0).max(Vector2(160.0, 160.0))

	# Total grid width in radius units = (cols + 0.5) * SQRT3
	# Total grid height in radius units = (rows - 1) * 1.5 + 2.0
	var width_units: float = (float(_cols) + 0.5) * HexMath.SQRT3
	var height_units: float = (float(_rows) - 1.0) * 1.5 + 2.0

	_hex_radius = clampf(minf(usable.x / width_units, usable.y / height_units), 32.0, 92.0)

	var grid_px := Vector2(width_units * _hex_radius, height_units * _hex_radius)
	_board_origin = (avail - grid_px) * 0.5
	var uv_scale: float = 1.0 / maxf(240.0, maxf(grid_px.x, grid_px.y) * 0.65)
	var hex_size := Vector2(HexMath.SQRT3 * _hex_radius, 2.0 * _hex_radius)

	for raw_k: Variant in _tiles:
		var coords: Vector2i = raw_k as Vector2i
		var tile: HexTile = _tiles[coords] as HexTile
		var center_rel: Vector2 = HexMath.hex_to_pixel(coords, _hex_radius) + (hex_size * 0.5)
		var top_left: Vector2 = _board_origin + center_rel - (hex_size * 0.5)
		tile.position = top_left
		tile.set_hex_radius(_hex_radius, center_rel - (hex_size * 0.5), uv_scale)


func _clear_tiles() -> void:
	for child: Node in get_children():
		remove_child(child)
		child.queue_free()
	_tiles.clear()
