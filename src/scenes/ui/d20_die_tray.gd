class_name D20DieTray
extends Control
## Custom pixel-drawn baize-and-brass icosahedron d20 roll tray for the 480x270 RollTrayOverlay.
## Purely diegetic visual feedback: shows raw die face, modifier sum, and outcome tier glow.

const TRAY_SIZE := Vector2(154.0, 76.0)

var has_rolled: bool = false
var raw_roll: int = 0
var net_modifier: int = 0
var final_total: int = 0
var target_dc: int = 10
var outcome: String = ""
var is_tumbling: bool = false
var _tumble_display_face: int = 20


func _ready() -> void:
	custom_minimum_size = TRAY_SIZE
	size = TRAY_SIZE
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func reset_tray(dc_val: int, mod_val: int) -> void:
	has_rolled = false
	is_tumbling = false
	raw_roll = 0
	net_modifier = mod_val
	final_total = 0
	target_dc = dc_val
	outcome = ""
	queue_redraw()


func set_tumble_face(face_val: int) -> void:
	is_tumbling = true
	_tumble_display_face = clampi(face_val, 1, 20)
	queue_redraw()


func set_result(result: Dictionary) -> void:
	is_tumbling = false
	has_rolled = true
	raw_roll = int(result.get("raw_roll", 1))
	net_modifier = int(result.get("net_modifier", 0))
	final_total = int(result.get("total", raw_roll + net_modifier))
	target_dc = int(result.get("target_dc", 10))
	outcome = String(result.get("outcome", ""))
	queue_redraw()


func _outcome_color() -> Color:
	match outcome:
		D20Resolver.OUTCOME_CRITICAL_SUCCESS:
			return Color(1.0, 0.86, 0.32, 1.0)
		D20Resolver.OUTCOME_CLEAN_SUCCESS:
			return Color(0.42, 0.90, 0.54, 1.0)
		D20Resolver.OUTCOME_COSTLY_SUCCESS:
			return Color(0.98, 0.68, 0.24, 1.0)
		D20Resolver.OUTCOME_HARD_FAIL:
			return Color(0.95, 0.28, 0.30, 1.0)
		_:
			return Color(0.76, 0.66, 0.42, 1.0)


func _draw() -> void:
	var w := size.x
	var h := size.y
	var accent := _outcome_color()

	# Recessed dark baize pit + brass bevel frame
	draw_rect(Rect2(0.0, 0.0, w, h), Color(0.06, 0.10, 0.09, 1.0), true)
	draw_rect(Rect2(3.0, 3.0, w - 6.0, h - 6.0), Color(0.09, 0.15, 0.13, 1.0), true)
	draw_rect(Rect2(0.0, 0.0, w, h), Color(0.54, 0.44, 0.24, 1.0), false, 1.0)
	draw_rect(Rect2(2.0, 2.0, w - 4.0, h - 4.0), Color(0.26, 0.22, 0.14, 1.0), false, 1.0)

	# Four corner brass rivets
	for pt in [Vector2(5.0, 5.0), Vector2(w - 6.0, 5.0), Vector2(5.0, h - 6.0), Vector2(w - 6.0, h - 6.0)]:
		draw_rect(Rect2(pt, Vector2(2.0, 2.0)), Color(0.78, 0.65, 0.34, 1.0), true)

	# Subtle outcome glow halo behind die when resolved
	var center := Vector2(w * 0.5, 31.0)
	if has_rolled:
		var glow := Color(accent.r, accent.g, accent.b, 0.18)
		draw_circle(center, 25.0, glow)
		draw_arc(center, 24.0, 0.0, TAU, 24, Color(accent.r, accent.g, accent.b, 0.55), 1.0)

	# Pixel-crisp icosahedron d20 hull (6-vertex hexagon + inner triangle + facet spokes)
	var radius := 21.0
	var outer := PackedVector2Array()
	for i in range(6):
		var ang := -PI * 0.5 + float(i) * (TAU / 6.0)
		outer.append(center + Vector2(cos(ang), sin(ang)) * radius)

	var inner := PackedVector2Array()
	for i in range(3):
		var ang := -PI * 0.5 + float(i) * (TAU / 3.0)
		inner.append(center + Vector2(cos(ang), sin(ang)) * (radius * 0.58))

	# Die shadow
	var shadow_poly := PackedVector2Array()
	for p in outer:
		shadow_poly.append(p + Vector2(2.0, 2.0))
	draw_colored_polygon(shadow_poly, Color(0.02, 0.03, 0.03, 0.65))

	# Base bone-ivory hull + shaded lower facets
	var body_col := Color(0.84, 0.78, 0.66, 1.0) if not has_rolled else Color(0.90, 0.84, 0.72, 1.0)
	draw_colored_polygon(outer, body_col)

	var shade_right := PackedVector2Array([outer[1], outer[2], outer[3], inner[1]])
	draw_colored_polygon(shade_right, Color(0.64, 0.57, 0.45, 0.75))
	var shade_left := PackedVector2Array([outer[3], outer[4], outer[5], inner[2]])
	draw_colored_polygon(shade_left, Color(0.72, 0.65, 0.52, 0.55))

	# Center face highlight
	draw_colored_polygon(inner, Color(0.94, 0.90, 0.80, 1.0))

	# Facet edge ink lines
	var edge_col := Color(0.22, 0.18, 0.13, 1.0)
	for i in range(6):
		draw_line(outer[i], outer[(i + 1) % 6], edge_col, 1.0)
	for i in range(3):
		draw_line(inner[i], inner[(i + 1) % 3], edge_col, 1.0)
	# Connect outer vertices to inner triangle vertices
	draw_line(outer[0], inner[0], edge_col, 1.0)
	draw_line(outer[1], inner[0], edge_col, 1.0)
	draw_line(outer[1], inner[1], edge_col, 1.0)
	draw_line(outer[2], inner[1], edge_col, 1.0)
	draw_line(outer[3], inner[1], edge_col, 1.0)
	draw_line(outer[3], inner[2], edge_col, 1.0)
	draw_line(outer[4], inner[2], edge_col, 1.0)
	draw_line(outer[5], inner[2], edge_col, 1.0)
	draw_line(outer[5], inner[0], edge_col, 1.0)

	# Die face number + bottom math strip drawn using ThemeDB fallback font
	var font := ThemeDB.fallback_font
	if font != null:
		var face_text := "d20"
		if is_tumbling:
			face_text = "%02d" % _tumble_display_face
		elif has_rolled:
			face_text = "%d" % raw_roll
		var face_size := 11 if has_rolled or is_tumbling else 8
		var face_w := font.get_string_size(face_text, HORIZONTAL_ALIGNMENT_LEFT, -1, face_size).x
		var face_col := Color(0.14, 0.11, 0.08, 1.0)
		if has_rolled and raw_roll == 20:
			face_col = Color(0.55, 0.36, 0.02, 1.0)
		elif has_rolled and raw_roll == 1:
			face_col = Color(0.72, 0.10, 0.12, 1.0)
		draw_string(
			font,
			Vector2(round(center.x - face_w * 0.5), round(center.y + 4.0)),
			face_text,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			face_size,
			face_col
		)

		# Bottom readout bar inside tray
		var strip_rect := Rect2(4.0, h - 18.0, w - 8.0, 14.0)
		draw_rect(strip_rect, Color(0.05, 0.06, 0.07, 0.90), true)
		draw_rect(strip_rect, Color(accent.r, accent.g, accent.b, 0.70), false, 1.0)

		var mod_sign := "+" if net_modifier >= 0 else ""
		var summary := ""
		if has_rolled:
			summary = "RAW %d %s%d = %d (DC %d)" % [raw_roll, mod_sign, net_modifier, final_total, target_dc]
		else:
			summary = "ROLL 1d20 %s%d vs DC %d" % [mod_sign, net_modifier, target_dc]
		var sum_w := font.get_string_size(summary, HORIZONTAL_ALIGNMENT_LEFT, -1, 7).x
		draw_string(
			font,
			Vector2(round(w * 0.5 - sum_w * 0.5), h - 8.0),
			summary,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			7,
			accent if has_rolled else Color(0.86, 0.82, 0.70, 1.0)
		)
