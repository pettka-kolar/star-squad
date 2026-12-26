# res://scripts/geoscape/earth_map.gd
# Custom-drawn low-detail interactive Earth globe map for Project Star Squad (GDD v1.1).
# Renders 6 stylized continents, exact radar coverage rings, detected UFOs, flying craft,
# bases, and mission sites with click hit-testing and base-placement mode.
class_name EarthMap
extends Control

signal base_selected(base_id: String)
signal ufo_selected(ufo_id: String)
signal mission_site_selected(site_id: String)
signal continent_clicked_for_base(continent_id: String, norm_pos: Vector2)

const COLOR_OCEAN := Color(0.031, 0.078, 0.149)         # #081426
const COLOR_GRID := Color(0.000, 0.831, 1.000, 0.12)
const COLOR_CONTINENT_FILL := Color(0.118, 0.314, 0.388)
const COLOR_CONTINENT_OUTLINE := Color(0.320, 0.820, 0.900, 0.85)
const COLOR_CONTINENT_HOVER := Color(0.176, 0.435, 0.502)
const COLOR_RADAR_FILL := Color(0.000, 0.831, 1.000, 0.10)
const COLOR_RADAR_RING := Color(0.000, 0.831, 1.000, 0.55)
const COLOR_BASE := Color(0.000, 0.831, 1.000)
const COLOR_SELECTED := Color(1.000, 0.820, 0.400)
const COLOR_FIGHTER := Color(0.478, 0.898, 0.510)
const COLOR_TRANSPORT := Color(0.227, 0.525, 1.000)

const GOAL_COLORS: Dictionary = {
	"scout": Color(0.478, 0.898, 0.510),             # #7AE582
	"harvest": Color(0.878, 0.251, 0.984),           # #E040FB
	"propaganda": Color(0.608, 0.365, 0.898),        # #9B5DE5
	"construct_outpost": Color(1.000, 0.560, 0.220), # #FF8F38
	"raid": Color(0.902, 0.224, 0.275),              # #E63946
}

const SITE_COLORS: Dictionary = {
	"crashed_ufo": Color(1.000, 0.820, 0.400),
	"landed_ufo": Color(0.878, 0.251, 0.984),
	"city_crisis": Color(0.902, 0.224, 0.275),
	"alien_outpost": Color(1.000, 0.480, 0.180),
}

var _state: RunState
var _selected_kind: String = "" # base | ufo | site
var _selected_id: String = ""
var _base_placement_mode: bool = false
var _hover_norm := Vector2(-1.0, -1.0)
var _pulse_time: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true


func _process(delta: float) -> void:
	_pulse_time += delta
	if _state != null:
		queue_redraw()


func set_run_state(run_state: RunState) -> void:
	_state = run_state
	queue_redraw()


func set_selection(kind: String, entity_id: String) -> void:
	_selected_kind = kind
	_selected_id = entity_id
	queue_redraw()


func set_base_placement_mode(active: bool) -> void:
	_base_placement_mode = active
	mouse_default_cursor_shape = Control.CURSOR_CROSS if active else Control.CURSOR_ARROW
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if _state == null:
		return

	if event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		_hover_norm = _screen_to_norm(mm.position)
		if _base_placement_mode:
			queue_redraw()
		return

	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT or not mb.pressed:
			return
		var click_pos: Vector2 = mb.position
		var norm_pos: Vector2 = _screen_to_norm(click_pos)

		if _base_placement_mode:
			var cont_id: String = RunState.find_continent_at(norm_pos)
			if not cont_id.is_empty():
				continent_clicked_for_base.emit(cont_id, norm_pos)
			return

		# Priority hit-testing: detected UFOs -> Mission Sites -> Bases
		var hit_radius: float = 18.0
		for ufo: Dictionary in _state.ufos:
			if not bool(ufo.get("detected", false)):
				continue
			var u_screen: Vector2 = _norm_to_screen(ufo["pos"] as Vector2)
			if click_pos.distance_to(u_screen) <= hit_radius:
				ufo_selected.emit(str(ufo["id"]))
				return

		for site: Dictionary in _state.mission_sites:
			var s_screen: Vector2 = _norm_to_screen(site["pos"] as Vector2)
			if click_pos.distance_to(s_screen) <= hit_radius:
				mission_site_selected.emit(str(site["id"]))
				return

		for base: Dictionary in _state.bases:
			var b_screen: Vector2 = _norm_to_screen(base["pos"] as Vector2)
			if click_pos.distance_to(b_screen) <= hit_radius + 4.0:
				base_selected.emit(str(base["id"]))
				return


func _draw() -> void:
	var w: float = size.x
	var h: float = size.y
	if w < 10.0 or h < 10.0:
		return

	# 1. Deep navy ocean backdrop
	draw_rect(Rect2(Vector2.ZERO, size), COLOR_OCEAN, true)

	# 2. Subtle lat/lon tactical gridlines
	for i: int in range(1, 10):
		var gx: float = w * (float(i) / 10.0)
		draw_line(Vector2(gx, 0.0), Vector2(gx, h), COLOR_GRID, 1.0)
	for j: int in range(1, 6):
		var gy: float = h * (float(j) / 6.0)
		draw_line(Vector2(0.0, gy), Vector2(w, gy), COLOR_GRID, 1.0)

	# 3. Stylized continents
	var hover_cont: String = RunState.find_continent_at(_hover_norm) if _base_placement_mode and _hover_norm.x >= 0.0 else ""
	for cid: String in RunState.CONTINENT_IDS:
		var poly_arr: Array = RunState.CONTINENT_POLYGONS[cid] as Array
		var screen_pts := PackedVector2Array()
		for pt: Variant in poly_arr:
			screen_pts.append(_norm_to_screen(pt as Vector2))
		var fill_col: Color = COLOR_CONTINENT_HOVER if (cid == hover_cont) else COLOR_CONTINENT_FILL
		draw_colored_polygon(screen_pts, fill_col)
		var outline_pts := PackedVector2Array(screen_pts)
		outline_pts.append(screen_pts[0])
		draw_polyline(outline_pts, COLOR_SELECTED if (cid == hover_cont) else COLOR_CONTINENT_OUTLINE, 2.0, true)

	if _state == null:
		return

	# 4. Radar coverage rings (true screen-space circles so radar never stretches into ovals)
	for base: Dictionary in _state.bases:
		var r_range: float = _state.get_base_radar_range(base)
		if r_range <= 0.0:
			continue
		var center_n: Vector2 = base["pos"] as Vector2
		var center_px: Vector2 = _norm_to_screen(center_n)
		var r_px: float = r_range * minf(size.x, size.y)
		var ring_pts := PackedVector2Array()
		for k: int in range(65):
			var angle: float = TAU * (float(k) / 64.0)
			ring_pts.append(center_px + Vector2(cos(angle) * r_px, sin(angle) * r_px))
		draw_colored_polygon(ring_pts.slice(0, 64), COLOR_RADAR_FILL)
		draw_polyline(ring_pts, COLOR_RADAR_RING, 1.6, true)

	# 5. Flight trajectories & active craft
	for fighter: Dictionary in _state.fighters:
		var st: String = str(fighter.get("status", "ready"))
		if st == "ready" or st == "destroyed":
			continue
		var f_pos: Vector2 = _norm_to_screen(fighter["pos"] as Vector2)
		var f_tgt: Vector2 = _norm_to_screen(fighter["target_pos"] as Vector2)
		draw_line(f_pos, f_tgt, Color(COLOR_FIGHTER.r, COLOR_FIGHTER.g, COLOR_FIGHTER.b, 0.72), 2.0, true)
		var f_tex: Texture2D = AssetLibrary.get_geoscape_icon("fighter_craft")
		if f_tex != null:
			draw_texture_rect(f_tex, Rect2(f_pos - Vector2(14, 14), Vector2(28, 28)), false)
		else:
			_draw_diamond(f_pos, 7.0, COLOR_FIGHTER, Color(0.05, 0.12, 0.18))

	for transport: Dictionary in _state.transports:
		var tst: String = str(transport.get("status", "ready"))
		if tst != "in_flight":
			continue
		var t_pos: Vector2 = _norm_to_screen(transport["pos"] as Vector2)
		var t_tgt: Vector2 = _norm_to_screen(transport["target_pos"] as Vector2)
		draw_line(t_pos, t_tgt, Color(COLOR_TRANSPORT.r, COLOR_TRANSPORT.g, COLOR_TRANSPORT.b, 0.75), 2.0, true)
		var tr_tex: Texture2D = AssetLibrary.get_geoscape_icon("transport_craft")
		if tr_tex != null:
			draw_texture_rect(tr_tex, Rect2(t_pos - Vector2(14, 14), Vector2(28, 28)), false)
		else:
			draw_rect(Rect2(t_pos - Vector2(6, 5), Vector2(12, 10)), COLOR_TRANSPORT, true)
			draw_rect(Rect2(t_pos - Vector2(6, 5), Vector2(12, 10)), Color(1, 1, 1, 0.85), false, 1.5)

	# 6. Player Bases
	var font: Font = ThemeDB.fallback_font
	for base: Dictionary in _state.bases:
		var bid: String = str(base["id"])
		var b_pos: Vector2 = _norm_to_screen(base["pos"] as Vector2)
		var is_sel: bool = (_selected_kind == "base" and _selected_id == bid)
		if is_sel:
			draw_circle(b_pos, 20.0, Color(COLOR_SELECTED.r, COLOR_SELECTED.g, COLOR_SELECTED.b, 0.30))
		var b_tex: Texture2D = AssetLibrary.get_geoscape_icon("base_hq")
		if b_tex != null:
			draw_texture_rect(b_tex, Rect2(b_pos - Vector2(16, 16), Vector2(32, 32)), false)
		else:
			draw_rect(Rect2(b_pos - Vector2(8, 8), Vector2(16, 16)), Color(0.06, 0.12, 0.22), true)
			draw_rect(Rect2(b_pos - Vector2(8, 8), Vector2(16, 16)), COLOR_SELECTED if is_sel else COLOR_BASE, false, 2.5)
			draw_circle(b_pos, 3.5, COLOR_BASE)
		if font != null:
			var b_label: String = _get_base_display_name(base)
			draw_string(font, b_pos + Vector2(-28, 26), b_label, HORIZONTAL_ALIGNMENT_LEFT, 110, 12, Color(0.92, 0.97, 1.0))

	# 7. Mission Sites
	for site: Dictionary in _state.mission_sites:
		var sid: String = str(site["id"])
		var s_type: String = str(site.get("mission_type", "landed_ufo"))
		var s_pos: Vector2 = _norm_to_screen(site["pos"] as Vector2)
		var s_col: Color = SITE_COLORS.get(s_type, COLOR_SELECTED) as Color
		var is_sel: bool = (_selected_kind == "site" and _selected_id == sid)
		if is_sel:
			draw_circle(s_pos, 20.0, Color(COLOR_SELECTED.r, COLOR_SELECTED.g, COLOR_SELECTED.b, 0.32))
		var s_tex: Texture2D = AssetLibrary.get_geoscape_icon("mission_" + s_type)
		if s_tex != null:
			draw_texture_rect(s_tex, Rect2(s_pos - Vector2(15, 15), Vector2(30, 30)), false)
		else:
			_draw_triangle(s_pos, 10.0, s_col, Color(0.06, 0.10, 0.16))
		if font != null:
			var tag: String = _get_site_short_tag(s_type)
			draw_string(font, s_pos + Vector2(-24, 24), tag, HORIZONTAL_ALIGNMENT_LEFT, 96, 11, s_col.lightened(0.25))

	# 8. Detected UFOs (pulsing icons; undetected UFOs stay strictly hidden!)
	var pulse: float = 0.5 + 0.5 * sin(_pulse_time * 5.0)
	for ufo: Dictionary in _state.ufos:
		if not bool(ufo.get("detected", false)):
			continue
		var uid: String = str(ufo["id"])
		var goal: String = str(ufo.get("goal", "scout"))
		var u_pos: Vector2 = _norm_to_screen(ufo["pos"] as Vector2)
		var u_col: Color = GOAL_COLORS.get(goal, COLOR_SELECTED) as Color
		var is_sel: bool = (_selected_kind == "ufo" and _selected_id == uid)

		draw_arc(u_pos, 14.0 + pulse * 6.0, 0.0, TAU, 24, Color(u_col.r, u_col.g, u_col.b, 0.55 - pulse * 0.25), 2.0)
		if is_sel:
			draw_arc(u_pos, 20.0, 0.0, TAU, 24, COLOR_SELECTED, 2.5)
		var u_tex: Texture2D = AssetLibrary.get_geoscape_icon("ufo_saucer")
		if u_tex != null:
			draw_texture_rect(u_tex, Rect2(u_pos - Vector2(15, 15), Vector2(30, 30)), false)
		else:
			draw_circle(u_pos, 8.0, u_col)
			draw_arc(u_pos, 8.0, 0.0, TAU, 20, Color(0.06, 0.10, 0.16), 2.0)
			draw_circle(u_pos, 3.0, Color(1, 1, 1, 0.92))

	# 9. Border frame
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.0, 0.831, 1.0, 0.5), false, 2.0)


func _draw_diamond(center: Vector2, radius: float, fill: Color, stroke: Color) -> void:
	var pts := PackedVector2Array([
		center + Vector2(0, -radius),
		center + Vector2(radius, 0),
		center + Vector2(0, radius),
		center + Vector2(-radius, 0),
	])
	draw_colored_polygon(pts, fill)
	pts.append(pts[0])
	draw_polyline(pts, stroke, 1.5, true)


func _draw_triangle(center: Vector2, radius: float, fill: Color, stroke: Color) -> void:
	var pts := PackedVector2Array([
		center + Vector2(0, -radius),
		center + Vector2(radius, radius * 0.78),
		center + Vector2(-radius, radius * 0.78),
	])
	draw_colored_polygon(pts, fill)
	pts.append(pts[0])
	draw_polyline(pts, stroke, 1.8, true)


func _norm_to_screen(norm_pos: Vector2) -> Vector2:
	return Vector2(norm_pos.x * size.x, norm_pos.y * size.y)


func _screen_to_norm(screen_pos: Vector2) -> Vector2:
	if size.x <= 0.0 or size.y <= 0.0:
		return Vector2(-1.0, -1.0)
	return Vector2(clampf(screen_pos.x / size.x, 0.0, 1.0), clampf(screen_pos.y / size.y, 0.0, 1.0))


func _get_base_display_name(base: Dictionary) -> String:
	var loc: Node = _get_loc()
	var name_key: String = str(base.get("name_key", ""))
	if not name_key.is_empty() and loc != null and loc.has_method("t"):
		return str(loc.call("t", name_key, {"num": int(base.get("name_num", 2))}))
	return str(base.get("name", ""))


func _get_site_short_tag(mission_type: String) -> String:
	var loc: Node = _get_loc()
	var key: String = "geoscape.site_tag." + mission_type
	if loc != null and loc.has_method("t"):
		return str(loc.call("t", key, {}, "map_tag"))
	return mission_type.to_upper()


func _get_loc() -> Node:
	var loop: MainLoop = Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root.get_node_or_null("Loc")
	return null
