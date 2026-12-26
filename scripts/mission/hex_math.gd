# res://scripts/mission/hex_math.gd
# Pure pointy-top odd-r offset hexagon math helper for Project Star Squad (GDD v1.2).
class_name HexMath
extends RefCounted

const SQRT3: float = 1.7320508075688772

# Direction indices 0..5 match the 6 edges counter-clockwise starting East:
#   0 = E, 1 = NE, 2 = NW, 3 = W, 4 = SW, 5 = SE
const EVEN_ROW_DIRS: Array[Vector2i] = [
	Vector2i(1, 0),   # 0: E
	Vector2i(0, -1),  # 1: NE
	Vector2i(-1, -1), # 2: NW
	Vector2i(-1, 0),  # 3: W
	Vector2i(-1, 1),  # 4: SW
	Vector2i(0, 1),   # 5: SE
]

const ODD_ROW_DIRS: Array[Vector2i] = [
	Vector2i(1, 0),   # 0: E
	Vector2i(1, -1),  # 1: NE
	Vector2i(0, -1),  # 2: NW
	Vector2i(-1, 0),  # 3: W
	Vector2i(0, 1),   # 4: SW
	Vector2i(1, 1),   # 5: SE
]


static func offset_to_axial(coords: Vector2i) -> Vector2i:
	var q: int = coords.x - ((coords.y - (coords.y & 1)) >> 1)
	var r: int = coords.y
	return Vector2i(q, r)


static func axial_to_offset(axial: Vector2i) -> Vector2i:
	var col: int = axial.x + ((axial.y - (axial.y & 1)) >> 1)
	var row: int = axial.y
	return Vector2i(col, row)


static func get_neighbor_in_dir(coords: Vector2i, dir_idx: int) -> Vector2i:
	var d: int = ((dir_idx % 6) + 6) % 6
	var dirs: Array[Vector2i] = ODD_ROW_DIRS if (coords.y & 1) == 1 else EVEN_ROW_DIRS
	return coords + dirs[d]


static func get_neighbors(coords: Vector2i, cols: int, rows: int) -> Array[Vector2i]:
	var dirs: Array[Vector2i] = ODD_ROW_DIRS if (coords.y & 1) == 1 else EVEN_ROW_DIRS
	var out: Array[Vector2i] = []
	for d: Vector2i in dirs:
		var n: Vector2i = coords + d
		if n.x >= 0 and n.x < cols and n.y >= 0 and n.y < rows:
			out.append(n)
	return out


static func get_edge_direction_index(from_coords: Vector2i, to_coords: Vector2i) -> int:
	var dirs: Array[Vector2i] = ODD_ROW_DIRS if (from_coords.y & 1) == 1 else EVEN_ROW_DIRS
	var delta: Vector2i = to_coords - from_coords
	for i: int in range(6):
		if dirs[i] == delta:
			return i
	return -1


static func hex_distance(a: Vector2i, b: Vector2i) -> int:
	var ax_a: Vector2i = offset_to_axial(a)
	var ax_b: Vector2i = offset_to_axial(b)
	var dq: int = ax_a.x - ax_b.x
	var dr: int = ax_a.y - ax_b.y
	var ds: int = (-ax_a.x - ax_a.y) - (-ax_b.x - ax_b.y)
	return (absi(dq) + absi(dr) + absi(ds)) >> 1


static func hex_to_pixel(coords: Vector2i, radius: float) -> Vector2:
	var x: float = radius * SQRT3 * (float(coords.x) + 0.5 * float(coords.y & 1))
	var y: float = radius * 1.5 * float(coords.y)
	return Vector2(x, y)


static func pixel_to_hex(pos: Vector2, radius: float) -> Vector2i:
	if radius <= 0.0001:
		return Vector2i.ZERO
	var qf: float = (SQRT3 / 3.0 * pos.x - (1.0 / 3.0) * pos.y) / radius
	var rf: float = ((2.0 / 3.0) * pos.y) / radius
	var sf: float = -qf - rf

	var rq: float = round(qf)
	var rr: float = round(rf)
	var rs: float = round(sf)

	var q_diff: float = absf(rq - qf)
	var r_diff: float = absf(rr - rf)
	var s_diff: float = absf(rs - sf)

	if q_diff > r_diff and q_diff > s_diff:
		rq = -rr - rs
	elif r_diff > s_diff:
		rr = -rq - rs

	return axial_to_offset(Vector2i(int(rq), int(rr)))


static func get_hex_polygon(radius: float, center: Vector2 = Vector2.ZERO) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i: int in range(6):
		var angle_rad: float = deg_to_rad(60.0 * float(i) - 30.0)
		pts.append(center + Vector2(cos(angle_rad) * radius, sin(angle_rad) * radius))
	return pts


static func is_point_in_hex(local_pos: Vector2, center: Vector2, radius: float) -> bool:
	if radius <= 0.0001:
		return false
	var p: Vector2 = (local_pos - center).abs()
	var apothem: float = radius * (SQRT3 * 0.5)
	if p.x > apothem or p.y > radius:
		return false
	return (p.x + SQRT3 * p.y) <= (SQRT3 * radius)


static func get_compass_direction_key(from_coords: Vector2i, to_coords: Vector2i) -> String:
	if from_coords == to_coords:
		return "hud.compass.here"
	var p_from: Vector2 = hex_to_pixel(from_coords, 1.0)
	var p_to: Vector2 = hex_to_pixel(to_coords, 1.0)
	var d: Vector2 = p_to - p_from
	if d.length() < 0.001:
		return "hud.compass.here"
	var angle: float = rad_to_deg(atan2(d.y, d.x))
	# -180..180 where 0=E, 90=S, -90=N
	if angle >= -22.5 and angle < 22.5:
		return "hud.compass.east"
	elif angle >= 22.5 and angle < 67.5:
		return "hud.compass.southeast"
	elif angle >= 67.5 and angle < 112.5:
		return "hud.compass.south"
	elif angle >= 112.5 and angle < 157.5:
		return "hud.compass.southwest"
	elif angle >= 157.5 or angle < -157.5:
		return "hud.compass.west"
	elif angle >= -157.5 and angle < -112.5:
		return "hud.compass.northwest"
	elif angle >= -112.5 and angle < -67.5:
		return "hud.compass.north"
	else:
		return "hud.compass.northeast"
