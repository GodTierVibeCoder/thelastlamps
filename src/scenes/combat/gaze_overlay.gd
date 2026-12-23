class_name GazeOverlay
extends Node2D
## Foreground diegetic combat overlay for the Over-the-Shoulder stage:
##   - Brass Reticle crosshairs on Watched (in-focus) Sight-Sensitive enemies
##   - Pulsing crimson broken-reticle brackets on Unwatched (defocused) enemies
##   - Concentric bronze acoustic sound ripples on Bell-Ear Listeners
##   - Subtle Gaze sightline filaments & Glance Arrow / Delay Tick / Interrupt / Bluff Bait hover previews.

const COLOR_RETICLE_BRASS := Color(0.92, 0.78, 0.42, 0.88)
const COLOR_GAZE_PROTAG := Color(0.96, 0.82, 0.44, 0.58)
const COLOR_GAZE_ALLY := Color(0.70, 0.86, 0.54, 0.52)
const COLOR_GAZE_DROP_RISK := Color(0.98, 0.60, 0.20, 0.95)
const COLOR_GLANCE_ARROW := Color(1.0, 0.90, 0.28, 0.98)
const COLOR_UNWATCHED_RED := Color(0.95, 0.20, 0.24, 0.95)
const COLOR_ACOUSTIC_GOLD := Color(0.94, 0.74, 0.34, 0.72)
const COLOR_INTERRUPT_RED := Color(1.0, 0.22, 0.30, 0.95)
const COLOR_BLUFF_BAIT := Color(0.76, 0.46, 0.98, 0.95)
const COLOR_DELAY_TICK := Color(0.98, 0.78, 0.32, 0.98)

var unit_positions: Dictionary = {}
var eye_offsets: Dictionary = {}
var gaze_links: Array[Dictionary] = []
var watched_sight_ids: Array[String] = []
var unwatched_unit_ids: Array[String] = []
var listener_states: Dictionary = {} # enemy_id -> BellEarAI state String
var selected_watcher_id: String = ""
var hover_preview: Dictionary = {}
var _pulse_time: float = 0.0


func _process(delta: float) -> void:
	_pulse_time += delta
	queue_redraw()


func update_overlay(
	positions: Dictionary,
	offsets: Dictionary,
	links: Array[Dictionary],
	unwatched_ids: Array[String],
	active_watcher_id: String,
	preview: Dictionary,
	watched_ids: Array[String] = [],
	listeners: Dictionary = {}
) -> void:
	unit_positions = positions.duplicate()
	eye_offsets = offsets.duplicate()
	gaze_links = links.duplicate(true)
	unwatched_unit_ids = unwatched_ids.duplicate()
	watched_sight_ids = watched_ids.duplicate()
	listener_states = listeners.duplicate()
	selected_watcher_id = active_watcher_id
	hover_preview = preview.duplicate(true)
	queue_redraw()


func is_showing_glance_arrow() -> bool:
	return bool(hover_preview.get("will_trigger_glance_arrow", false))


func is_showing_delay_tick() -> bool:
	return bool(hover_preview.get("will_trigger_delay_tick", false))


func is_showing_interrupt_warning() -> bool:
	return bool(hover_preview.get("will_trigger_listener_interrupt", false))


func is_showing_bluff_bait() -> bool:
	return bool(hover_preview.get("will_bait_listener", false))


func _draw() -> void:
	_draw_rear_lane_threshold()
	_draw_watched_reticles()
	_draw_unwatched_outlines()
	_draw_listener_acoustic_ripples()
	_draw_gaze_filaments()
	_draw_hover_preview()


func _draw_rear_lane_threshold() -> void:
	if not unit_positions.has("LANE_REAR"):
		return
	var c: Vector2 = unit_positions["LANE_REAR"]
	var rect := Rect2(c - Vector2(36.0, 6.0), Vector2(72.0, 12.0))
	draw_rect(rect, Color(0.06, 0.07, 0.10, 0.72), true)
	_draw_dashed_rect(rect, Color(0.42, 0.46, 0.54, 0.55), 1.0)


func _draw_watched_reticles() -> void:
	var risk_targets: Array = hover_preview.get("unwatched_risk_targets", [])
	for uid in watched_sight_ids:
		if not unit_positions.has(uid) or risk_targets.has(uid):
			continue
		var center: Vector2 = unit_positions[uid] + Vector2(0.0, -4.0)
		var r := 9.0
		draw_arc(center, r, 0.0, TAU, 24, COLOR_RETICLE_BRASS, 1.0)
		draw_line(center + Vector2(-r - 4.0, 0.0), center + Vector2(-4.0, 0.0), COLOR_RETICLE_BRASS, 1.0)
		draw_line(center + Vector2(4.0, 0.0), center + Vector2(r + 4.0, 0.0), COLOR_RETICLE_BRASS, 1.0)
		draw_line(center + Vector2(0.0, -r - 4.0), center + Vector2(0.0, -4.0), COLOR_RETICLE_BRASS, 1.0)
		draw_line(center + Vector2(0.0, 4.0), center + Vector2(0.0, r + 4.0), COLOR_RETICLE_BRASS, 1.0)


func _draw_unwatched_outlines() -> void:
	var pulse := 0.58 + 0.42 * sin(_pulse_time * 6.0)
	var col := Color(COLOR_UNWATCHED_RED.r, COLOR_UNWATCHED_RED.g, COLOR_UNWATCHED_RED.b, pulse)
	for uid in unwatched_unit_ids:
		if not unit_positions.has(uid):
			continue
		var center: Vector2 = unit_positions[uid]
		_draw_corner_brackets(Rect2(center - Vector2(18.0, 26.0), Vector2(36.0, 52.0)), col, 7.0, 1.5)


func _draw_listener_acoustic_ripples() -> void:
	var hover_ch := String(hover_preview.get("channel", ""))
	var loud_hover := (
		hover_ch == CommandChannel.SHOUT
		or hover_ch == CommandChannel.CODED_CALLOUT
		or hover_ch == CommandChannel.TACTICAL_BLUFF
	)
	var interrupt_warn := is_showing_interrupt_warning()
	var bluff_warn := is_showing_bluff_bait()

	for lid in listener_states.keys():
		var uid := String(lid)
		if not unit_positions.has(uid):
			continue
		var l_state := String(listener_states[lid])
		var center: Vector2 = unit_positions[uid] + Vector2(0.0, -8.0)
		var col := COLOR_ACOUSTIC_GOLD
		var rings := 2
		if interrupt_warn:
			col = COLOR_INTERRUPT_RED
			rings = 3
		elif bluff_warn:
			col = COLOR_BLUFF_BAIT
			rings = 3
		elif loud_hover or l_state == BellEarAI.STATE_CLOCKING or l_state == BellEarAI.STATE_READY_INTERRUPT:
			rings = 3
		else:
			col = Color(COLOR_ACOUSTIC_GOLD.r, COLOR_ACOUSTIC_GOLD.g, COLOR_ACOUSTIC_GOLD.b, 0.35)

		for r_idx in range(rings):
			var phase := fmod(_pulse_time * 1.1 + float(r_idx) * 0.35, 1.0)
			var rad := 16.0 + float(r_idx) * 7.0 + phase * 5.0
			var alpha := col.a * (1.0 - phase * 0.45)
			var c := Color(col.r, col.g, col.b, alpha)
			# Left and right curved acoustic brackets around bronze diving-bell
			draw_arc(center, rad, PI * 0.72, PI * 1.28, 12, c, 1.2)
			draw_arc(center, rad, -PI * 0.28, PI * 0.28, 12, c, 1.2)


func _draw_gaze_filaments() -> void:
	var preview_breaker_id := ""
	if bool(hover_preview.get("will_break_gaze", false)):
		preview_breaker_id = String(hover_preview.get("target_ally_id", ""))

	for link in gaze_links:
		var from_id := String(link.get("from_id", ""))
		var to_id := String(link.get("to_id", ""))
		if not unit_positions.has(from_id) or not unit_positions.has(to_id):
			continue
		var from_pt := _anchor_point(from_id)
		var to_pt := _target_point(to_id)
		var is_protag := bool(link.get("is_protagonist", false))
		var col := COLOR_GAZE_PROTAG if is_protag else COLOR_GAZE_ALLY
		var width := 1.4 if from_id == selected_watcher_id else 1.0
		if from_id == preview_breaker_id:
			col = Color(col.r, col.g, col.b, 0.20)
		_draw_arrow(from_pt, to_pt, col, width, to_id == "LANE_REAR")


func _draw_hover_preview() -> void:
	if hover_preview.is_empty():
		return

	var ally_id := String(hover_preview.get("target_ally_id", ""))
	var protag_id := String(hover_preview.get("protagonist_id", "PROTAGONIST"))

	# 1. Glance Arrow (PENCIL_FOG Shout) or Gaze Break Preview (clean Hand Sign / Bluff Key)
	if bool(hover_preview.get("will_trigger_glance_arrow", false)):
		if unit_positions.has(ally_id) and unit_positions.has(protag_id):
			_draw_arrow(_anchor_point(ally_id), _anchor_point(protag_id), COLOR_GLANCE_ARROW, 2.0, true)
	elif bool(hover_preview.get("will_break_gaze", false)):
		if unit_positions.has(ally_id) and unit_positions.has(protag_id):
			_draw_arrow(_anchor_point(ally_id), _anchor_point(protag_id), COLOR_GAZE_DROP_RISK, 1.6, true)

	# 2. Dashed amber warning brackets around any Slip that will defocus into UNWATCHED
	for risk_id_variant in hover_preview.get("unwatched_risk_targets", []):
		var risk_id := String(risk_id_variant)
		if unit_positions.has(risk_id):
			var center: Vector2 = unit_positions[risk_id]
			var rect := Rect2(center - Vector2(18.0, 26.0), Vector2(36.0, 52.0))
			_draw_dashed_rect(rect, COLOR_GAZE_DROP_RISK, 1.5)

	# 3. Delay Tick hourglass icon beside ally for foggy Hand Sign
	if bool(hover_preview.get("will_trigger_delay_tick", false)) and unit_positions.has(ally_id):
		var pos: Vector2 = unit_positions[ally_id] + Vector2(20.0, -14.0)
		_draw_hourglass_icon(pos, COLOR_DELAY_TICK)

	# 4. Listener Interrupt Warning strike line
	if bool(hover_preview.get("will_trigger_listener_interrupt", false)) and unit_positions.has(ally_id):
		for lid_variant in hover_preview.get("listener_ids", []):
			var lid := String(lid_variant)
			if unit_positions.has(lid):
				_draw_arrow(_target_point(lid), _anchor_point(ally_id), COLOR_INTERRUPT_RED, 2.0, true)

	# 5. Bluff Bait Decoy arc
	if bool(hover_preview.get("will_bait_listener", false)):
		for lid_variant in hover_preview.get("listener_ids", []):
			var lid := String(lid_variant)
			if unit_positions.has(protag_id) and unit_positions.has(lid):
				_draw_arrow(_anchor_point(protag_id), _target_point(lid), COLOR_BLUFF_BAIT, 2.0, true)


func _anchor_point(unit_id: String) -> Vector2:
	var base: Vector2 = unit_positions.get(unit_id, Vector2.ZERO)
	var offset: Vector2 = eye_offsets.get(unit_id, Vector2.ZERO)
	return (base + offset).round()


func _target_point(unit_id: String) -> Vector2:
	return (unit_positions.get(unit_id, Vector2.ZERO) as Vector2).round()


func _draw_arrow(from_pt: Vector2, to_pt: Vector2, color: Color, width: float, dashed: bool) -> void:
	var dir := to_pt - from_pt
	var length := dir.length()
	if length < 6.0:
		return
	var unit_dir := dir / length
	var start := from_pt + unit_dir * 8.0
	var finish := to_pt - unit_dir * 12.0
	if (finish - start).dot(unit_dir) <= 0.0:
		finish = to_pt

	if dashed:
		draw_dashed_line(start, finish, color, width, 4.0)
	else:
		draw_line(start, finish, color, width)

	var perp := Vector2(-unit_dir.y, unit_dir.x)
	var head_a := finish - unit_dir * 5.0 + perp * 3.0
	var head_b := finish - unit_dir * 5.0 - perp * 3.0
	draw_colored_polygon(PackedVector2Array([finish, head_a, head_b]), color)


func _draw_corner_brackets(rect: Rect2, color: Color, arm: float, width: float) -> void:
	var x0 := rect.position.x
	var y0 := rect.position.y
	var x1 := rect.end.x
	var y1 := rect.end.y
	draw_line(Vector2(x0, y0), Vector2(x0 + arm, y0), color, width)
	draw_line(Vector2(x0, y0), Vector2(x0, y0 + arm), color, width)
	draw_line(Vector2(x1, y0), Vector2(x1 - arm, y0), color, width)
	draw_line(Vector2(x1, y0), Vector2(x1, y0 + arm), color, width)
	draw_line(Vector2(x0, y1), Vector2(x0 + arm, y1), color, width)
	draw_line(Vector2(x0, y1), Vector2(x0, y1 - arm), color, width)
	draw_line(Vector2(x1, y1), Vector2(x1 - arm, y1), color, width)
	draw_line(Vector2(x1, y1), Vector2(x1, y1 - arm), color, width)


func _draw_dashed_rect(rect: Rect2, color: Color, width: float) -> void:
	var tl := rect.position
	var tr := Vector2(rect.end.x, rect.position.y)
	var br := rect.end
	var bl := Vector2(rect.position.x, rect.end.y)
	draw_dashed_line(tl, tr, color, width, 4.0)
	draw_dashed_line(tr, br, color, width, 4.0)
	draw_dashed_line(br, bl, color, width, 4.0)
	draw_dashed_line(bl, tl, color, width, 4.0)


func _draw_hourglass_icon(center: Vector2, color: Color) -> void:
	var tl := center + Vector2(-4.0, -5.0)
	var tr := center + Vector2(4.0, -5.0)
	var bl := center + Vector2(-4.0, 5.0)
	var br := center + Vector2(4.0, 5.0)
	draw_line(tl, tr, color, 1.5)
	draw_line(bl, br, color, 1.5)
	draw_line(tl, br, color, 1.0)
	draw_line(tr, bl, color, 1.0)
