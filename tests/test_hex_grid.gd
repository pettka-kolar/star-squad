# res://tests/test_hex_grid.gd
# Test-first QA suite for pointy-top odd-r HexMath, seamless neighbor edge masks,
# HexTile exact hex hit-testing, and headless HexBoard lifecycle (GDD v1.2).
extends RefCounted

const HEX_MATH_PATH: String = "res://scripts/mission/hex_math.gd"
const HEX_TILE_SCENE_PATH: String = "res://scenes/mission/hex_tile.tscn"
const HEX_BOARD_SCENE_PATH: String = "res://scenes/mission/hex_board.tscn"
const HEX_SHADER_PATH: String = "res://shaders/hex_tile.gdshader"


func run(t: TestContext, game_data: Node) -> bool:
	t.expect_true(ResourceLoader.exists(HEX_MATH_PATH), "HexMath script exists at res://scripts/mission/hex_math.gd")
	t.expect_true(ResourceLoader.exists(HEX_SHADER_PATH), "hex_tile.gdshader exists at res://shaders/hex_tile.gdshader")
	t.expect_true(ResourceLoader.exists(HEX_TILE_SCENE_PATH), "hex_tile.tscn exists at res://scenes/mission/hex_tile.tscn")
	t.expect_true(ResourceLoader.exists(HEX_BOARD_SCENE_PATH), "hex_board.tscn exists at res://scenes/mission/hex_board.tscn")

	if ResourceLoader.exists(HEX_MATH_PATH):
		var hex_math_script: GDScript = ResourceLoader.load(HEX_MATH_PATH) as GDScript
		t.expect_true(hex_math_script != null, "HexMath script loads cleanly")
		if hex_math_script != null:
			_test_hex_math(t, hex_math_script)

	if ResourceLoader.exists(HEX_BOARD_SCENE_PATH) and ResourceLoader.exists(HEX_TILE_SCENE_PATH):
		_test_hex_board_and_tile_smoke(t, game_data)

	return true


func _test_hex_math(t: TestContext, hm: GDScript) -> void:
	# 1. Odd-r offset <-> axial round-trip across 10x10
	var rt_ok: bool = true
	for y: int in range(10):
		for x: int in range(10):
			var c := Vector2i(x, y)
			var ax: Vector2i = hm.call("offset_to_axial", c) as Vector2i
			var back: Vector2i = hm.call("axial_to_offset", ax) as Vector2i
			if back != c:
				rt_ok = false
	t.expect_true(rt_ok, "odd-r offset <-> axial round-trips across 10x10")

	# 2. Interior 6 neighbors for even row & odd row
	var even_n: Array = hm.call("get_neighbors", Vector2i(2, 2), 6, 6) as Array
	var odd_n: Array = hm.call("get_neighbors", Vector2i(2, 3), 6, 6) as Array
	t.expect_eq(even_n.size(), 6, "Even-row interior hex has 6 neighbors")
	t.expect_eq(odd_n.size(), 6, "Odd-row interior hex has 6 neighbors")

	# Verify symmetry: if B in neighbors(A), A in neighbors(B)
	var sym_ok: bool = true
	for y: int in range(5):
		for x: int in range(5):
			var a := Vector2i(x, y)
			var na: Array = hm.call("get_neighbors", a, 5, 5) as Array
			for raw_b: Variant in na:
				var b: Vector2i = raw_b as Vector2i
				var nb: Array = hm.call("get_neighbors", b, 5, 5) as Array
				if not nb.has(a):
					sym_ok = false
				var dir_idx: int = int(hm.call("get_edge_direction_index", a, b))
				if dir_idx < 0 or dir_idx > 5:
					sym_ok = false
	t.expect_true(sym_ok, "Hex neighbor relation and edge direction indices (0..5) are symmetric")

	# Corner clipping (0,0) in odd-r pointy-top has E=(1,0) and SE=(0,1) -> 2 neighbors
	var corner_n: Array = hm.call("get_neighbors", Vector2i(0, 0), 5, 5) as Array
	t.expect_eq(corner_n.size(), 2, "Top-left corner hex (0,0) has 2 in-bounds neighbors")

	# 3. Distance symmetry & triangle inequality
	var dist_ok: bool = true
	for p1: Vector2i in [Vector2i(0, 0), Vector2i(0, 2), Vector2i(2, 1), Vector2i(4, 2)]:
		for p2: Vector2i in [Vector2i(1, 3), Vector2i(4, 4), Vector2i(3, 0)]:
			var d12: int = int(hm.call("hex_distance", p1, p2))
			var d21: int = int(hm.call("hex_distance", p2, p1))
			var d_mid: int = int(hm.call("hex_distance", p1, Vector2i(2, 2))) + int(hm.call("hex_distance", Vector2i(2, 2), p2))
			if d12 != d21 or d12 > d_mid:
				dist_ok = false
	t.expect_true(dist_ok, "hex_distance satisfies symmetry and triangle inequality")

	# 4. hex_to_pixel <-> pixel_to_hex round-trip
	var px_ok: bool = true
	var radius: float = 48.0
	for y: int in range(6):
		for x: int in range(6):
			var c := Vector2i(x, y)
			var px: Vector2 = hm.call("hex_to_pixel", c, radius) as Vector2
			var back: Vector2i = hm.call("pixel_to_hex", px, radius) as Vector2i
			if back != c:
				px_ok = false
	t.expect_true(px_ok, "hex_to_pixel <-> pixel_to_hex round-trips cleanly")

	# 5. Exact point-in-hex boundary check (center true, bounding-box corner outside hex false)
	var center := Vector2(radius, radius)
	t.expect_true(bool(hm.call("is_point_in_hex", center, center, radius)), "Hex center is inside hex")
	t.expect_false(bool(hm.call("is_point_in_hex", Vector2(2.0, 2.0), center, radius)), "Bounding-box corner is outside pointy-top hex")

	# 6. Compass direction helper
	t.expect_eq(str(hm.call("get_compass_direction_key", Vector2i(0, 2), Vector2i(4, 2))), "hud.compass.east", "Compass bearing East")
	t.expect_eq(str(hm.call("get_compass_direction_key", Vector2i(2, 4), Vector2i(2, 0))), "hud.compass.north", "Compass bearing North")
	t.expect_eq(str(hm.call("get_compass_direction_key", Vector2i(2, 2), Vector2i(2, 2))), "hud.compass.here", "Compass bearing Here")


func _test_hex_board_and_tile_smoke(t: TestContext, game_data: Node) -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return

	var board_packed: PackedScene = ResourceLoader.load(HEX_BOARD_SCENE_PATH) as PackedScene
	t.expect_true(board_packed != null, "hex_board.tscn loads as PackedScene")
	if board_packed == null:
		return

	var board: Control = board_packed.instantiate() as Control
	board.size = Vector2(960.0, 640.0)
	tree.root.add_child(board)

	var gen := MissionGridGenerator.new(game_data)
	var grid: Dictionary = gen.generate_mission_grid("landed_ufo", 2)
	board.call("build_grid", grid)

	var start_coords: Vector2i = grid["start_coords"] as Vector2i
	var start_tile: Control = board.call("get_tile", start_coords) as Control
	t.expect_true(start_tile != null, "HexBoard creates Start HexTile")
	if start_tile != null:
		var shader_rect: Variant = start_tile.get("_shader_rect")
		t.expect_true(shader_rect is TextureRect, "HexTile shader surface is a TextureRect (not ColorRect, which lacks 0..1 UVs in Godot 4)")
		if shader_rect is TextureRect:
			var tex_rect: TextureRect = shader_rect as TextureRect
			t.expect_true(tex_rect.texture != null, "HexTile TextureRect has a non-null white texture for 0..1 shader UVs")
			t.expect_eq(tex_rect.size, start_tile.size, "HexTile shader surface matches tile size")
			t.expect_true(tex_rect.size.x > 40.0 and tex_rect.size.y > 40.0, "HexTile shader surface has non-trivial dimensions")
		var center: Vector2 = board.call("get_tile_global_center", start_coords) as Vector2
		t.expect_true(center.length() > 1.0, "HexBoard returns valid global center for popup anchoring")
		t.expect_true(start_tile.call("_has_point", start_tile.size * 0.5), "HexTile._has_point accepts center")
		t.expect_false(start_tile.call("_has_point", Vector2(1.0, 1.0)), "HexTile._has_point rejects bounding-box corner")

	# Edge mask on start tile should have bits set only for in-bounds revealed/cleared neighbors
	var start_mask: int = int(board.call("compute_neighbor_revealed_mask", start_coords, grid["tiles"]))
	t.expect_true(start_mask > 0, "Start tile has non-zero neighbor_revealed_mask")

	var first_rev: Control = board.call("find_first_revealed_tile") as Control
	t.expect_true(first_rev != null, "HexBoard finds at least 1 revealed selectable HexTile")

	tree.root.remove_child(board)
	board.free()
