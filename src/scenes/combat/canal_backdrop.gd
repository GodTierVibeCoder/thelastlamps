class_name CanalBackdrop
extends Node2D
## Procedurally draws the dark flooded Victorian-industrial canal corridor backdrop
## and volumetric lantern / Gaze light cones behind enemies and foreground party backs
## at native 280x236 arena coordinates (replaced by painted backdrops in Phase 6).

const STAGE_SIZE := Vector2(280.0, 236.0)

var unit_positions: Dictionary = {}
var lantern_offsets: Dictionary = {}
var gaze_links: Array[Dictionary] = []
var hover_preview: Dictionary = {}
var room_exposure: int = 0
var lantern_lit: bool = true
var _flicker_t: float = 0.0


func _process(delta: float) -> void:
	_flicker_t += delta
	queue_redraw()


func update_stage(
	positions: Dictionary,
	l_offsets: Dictionary,
	links: Array[Dictionary],
	preview: Dictionary,
	exposure: int,
	is_lit: bool
) -> void:
	unit_positions = positions.duplicate()
	lantern_offsets = l_offsets.duplicate()
	gaze_links = links.duplicate(true)
	hover_preview = preview.duplicate(true)
	room_exposure = exposure
	lantern_lit = is_lit
	queue_redraw()


func _draw() -> void:
	_draw_tunnel_architecture()
	_draw_hanging_exposure_lantern()
	_draw_volumetric_gaze_cones()


func _draw_tunnel_architecture() -> void:
	# Deep tunnel blackness
	draw_rect(Rect2(Vector2.ZERO, STAGE_SIZE), Color(0.04, 0.05, 0.07, 1.0))

	# Receding dark fog corridor center
	draw_rect(Rect2(Vector2(38.0, 22.0), Vector2(204.0, 120.0)), Color(0.06, 0.08, 0.10, 1.0))
	draw_rect(Rect2(Vector2(66.0, 34.0), Vector2(148.0, 96.0)), Color(0.08, 0.10, 0.12, 0.85))
	draw_rect(Rect2(Vector2(96.0, 46.0), Vector2(88.0, 74.0)), Color(0.05, 0.07, 0.09, 0.90))

	# Stone canal side walls with brick courses
	var wall_dark := Color(0.11, 0.13, 0.16, 1.0)
	var wall_mid := Color(0.16, 0.18, 0.21, 1.0)
	var mortar := Color(0.06, 0.07, 0.09, 1.0)
	draw_rect(Rect2(0.0, 0.0, 38.0, 152.0), wall_dark)
	draw_rect(Rect2(242.0, 0.0, 38.0, 152.0), wall_dark)

	# Upper stone arch vault rib
	var arch_pts: PackedVector2Array = []
	for i in range(17):
		var a := PI + (float(i) / 16.0) * PI
		arch_pts.append(Vector2(140.0 + cos(a) * 124.0, 62.0 + sin(a) * 52.0))
	draw_polyline(arch_pts, Color(0.20, 0.22, 0.26, 0.9), 4.0)
	var inner_arch: PackedVector2Array = []
	for i in range(17):
		var a := PI + (float(i) / 16.0) * PI
		inner_arch.append(Vector2(140.0 + cos(a) * 86.0, 76.0 + sin(a) * 42.0))
	draw_polyline(inner_arch, Color(0.14, 0.16, 0.19, 0.85), 3.0)

	# Brick horizontal seams on left/right piers
	for row in range(10):
		var y := float(row) * 14.0 + 10.0
		draw_rect(Rect2(2.0, y, 34.0, 12.0), wall_mid if row % 2 == 0 else wall_dark)
		draw_line(Vector2(0.0, y), Vector2(38.0, y), mortar, 1.0)
		draw_rect(Rect2(244.0, y, 34.0, 12.0), wall_mid if row % 2 == 1 else wall_dark)
		draw_line(Vector2(242.0, y), Vector2(280.0, y), mortar, 1.0)

	# Rusted iron drainage pipe running across left wall
	draw_rect(Rect2(8.0, 32.0, 6.0, 112.0), Color(0.24, 0.16, 0.12, 1.0))
	draw_line(Vector2(10.0, 32.0), Vector2(10.0, 144.0), Color(0.36, 0.24, 0.16, 1.0), 1.0)

	# Wet stone canal walkway curbs receding in perspective
	var left_curb := PackedVector2Array([Vector2(0.0, 236.0), Vector2(0.0, 142.0), Vector2(46.0, 118.0), Vector2(56.0, 118.0), Vector2(24.0, 236.0)])
	var right_curb := PackedVector2Array([Vector2(280.0, 236.0), Vector2(280.0, 142.0), Vector2(234.0, 118.0), Vector2(224.0, 118.0), Vector2(256.0, 236.0)])
	draw_colored_polygon(left_curb, Color(0.14, 0.16, 0.19, 1.0))
	draw_colored_polygon(right_curb, Color(0.14, 0.16, 0.19, 1.0))

	# Flooded canal water surface across midground & foreground
	var water_poly := PackedVector2Array([Vector2(24.0, 236.0), Vector2(56.0, 118.0), Vector2(224.0, 118.0), Vector2(256.0, 236.0)])
	draw_colored_polygon(water_poly, Color(0.06, 0.10, 0.12, 1.0))

	# Subtle wet water reflection ripples
	for i in range(9):
		var wy := 124.0 + float(i) * 12.0
		var inset := lerpf(62.0, 34.0, float(i) / 8.0)
		var shift := sin(_flicker_t * 1.4 + float(i) * 0.9) * 3.0
		draw_line(
			Vector2(inset + shift, wy),
			Vector2(280.0 - inset + shift, wy),
			Color(0.14, 0.21, 0.24, 0.32),
			1.0
		)


func _draw_hanging_exposure_lantern() -> void:
	# Hanging chain + brass lantern housing at top-center
	var lx := 140.0
	draw_line(Vector2(lx, 0.0), Vector2(lx, 12.0), Color(0.32, 0.28, 0.22, 1.0), 1.0)
	draw_rect(Rect2(lx - 5.0, 11.0, 10.0, 13.0), Color(0.24, 0.19, 0.12, 1.0))
	draw_rect(Rect2(lx - 5.0, 11.0, 10.0, 13.0), Color(0.62, 0.48, 0.26, 1.0), false, 1.0)

	if lantern_lit:
		var pulse := 0.90 + 0.10 * sin(_flicker_t * 5.0)
		var alert_boost := clampf(float(room_exposure) * 0.18, 0.0, 0.65)
		var flame_col := Color(0.98, 0.80 - alert_boost * 0.45, 0.34 - alert_boost * 0.2, 0.95)
		# Soft radial sodium lamp glow
		draw_circle(Vector2(lx, 18.0), (26.0 + float(room_exposure) * 7.0) * pulse, Color(flame_col.r, flame_col.g, flame_col.b, 0.08 + alert_boost * 0.06))
		draw_circle(Vector2(lx, 18.0), 13.0 * pulse, Color(flame_col.r, flame_col.g, flame_col.b, 0.16))
		draw_rect(Rect2(lx - 2.0, 14.0, 4.0, 7.0), flame_col)
		# Golden shimmer reflection on canal water directly beneath lantern
		draw_line(Vector2(lx - 14.0, 132.0), Vector2(lx + 14.0, 132.0), Color(flame_col.r, flame_col.g, flame_col.b, 0.18), 1.0)
		draw_line(Vector2(lx - 8.0, 144.0), Vector2(lx + 8.0, 144.0), Color(flame_col.r, flame_col.g, flame_col.b, 0.12), 1.0)
	else:
		# Snuffed lantern ember
		draw_rect(Rect2(lx - 1.0, 17.0, 2.0, 2.0), Color(0.65, 0.20, 0.16, 0.85))


func _draw_volumetric_gaze_cones() -> void:
	if not lantern_lit:
		return

	var preview_breaker_id := ""
	if bool(hover_preview.get("will_break_gaze", false)):
		preview_breaker_id = String(hover_preview.get("target_ally_id", ""))

	for link in gaze_links:
		var from_id := String(link.get("from_id", ""))
		var to_id := String(link.get("to_id", ""))
		if not unit_positions.has(from_id) or not unit_positions.has(to_id):
			continue
		if to_id == "PROTAGONIST" or to_id == "LANE_REAR":
			continue

		var base_from: Vector2 = unit_positions[from_id]
		var l_off: Vector2 = lantern_offsets.get(from_id, Vector2(8.0, -8.0))
		var origin := (base_from + l_off).round()
		var target: Vector2 = unit_positions[to_id]
		var dir := (target - origin)
		if dir.length() < 8.0:
			continue
		var unit_dir := dir.normalized()
		var perp := Vector2(-unit_dir.y, unit_dir.x)

		var is_protag := bool(link.get("is_protagonist", false))
		var dimming := (from_id == preview_breaker_id)
		var base_alpha := 0.05 if dimming else (0.17 if is_protag else 0.13)
		var beam_col := Color(0.98, 0.84, 0.44, base_alpha) if is_protag else Color(0.76, 0.88, 0.56, base_alpha)

		# Soft volumetric lantern cone fanning onto the watched enemy
		var spread_far := 22.0
		var cone := PackedVector2Array([
			origin - perp * 2.5,
			origin + perp * 2.5,
			target + perp * spread_far,
			target - perp * spread_far,
		])
		draw_colored_polygon(cone, beam_col)

		# Subtle illuminated floor/water pool beneath watched enemy
		if not dimming:
			draw_circle(target + Vector2(0.0, 22.0), 16.0, Color(beam_col.r, beam_col.g, beam_col.b, 0.12))
