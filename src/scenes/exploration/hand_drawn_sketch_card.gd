class_name HandDrawnSketchCard
extends Control
## Anti-Automap physical parchment sketch card.
## Never reveals unsketched rooms; only renders rooms after a mapper explicitly pauses to SKETCH.
## Displays smudged charcoal distortion if sketched under high Nerve (unreliable notes).

const ROOM_SLOTS := {
	"ROOM_01_NORTH_GATE": Vector2i(0, 0),
	"ROOM_02_EAST_SLUICE": Vector2i(1, 0),
	"ROOM_03_FACTOR_ALCOVE": Vector2i(2, 0),
	"ROOM_04_WET_ARCH": Vector2i(0, 1),
	"ROOM_05_BELL_SUMP": Vector2i(1, 1),
	"ROOM_06_TALLY_BOOTH": Vector2i(2, 1),
}

const ROOM_SHORT_NAMES := {
	"ROOM_01_NORTH_GATE": "R1 GATE",
	"ROOM_02_EAST_SLUICE": "R2 SLUICE",
	"ROOM_03_FACTOR_ALCOVE": "R3 FACTOR",
	"ROOM_04_WET_ARCH": "R4 ARCH",
	"ROOM_05_BELL_SUMP": "R5 SUMP",
	"ROOM_06_TALLY_BOOTH": "R6 BOOTH",
}

var current_room_id: String = ""
var hand_drawn_map: Dictionary = {}


func update_sketch(cur_room_id: String, sketch_map: Dictionary) -> void:
	current_room_id = cur_room_id
	hand_drawn_map = sketch_map.duplicate(true)
	queue_redraw()


func _draw() -> void:
	var w := size.x
	var h := size.y
	# Aged bone-parchment note sheet
	draw_rect(Rect2(0.0, 0.0, w, h), Color(0.84, 0.78, 0.66, 1.0), true)
	draw_rect(Rect2(0.0, 0.0, w, h), Color(0.46, 0.38, 0.26, 1.0), false, 1.0)
	# Brass tack at top center
	draw_circle(Vector2(w * 0.5, 6.0), 3.0, Color(0.76, 0.62, 0.28, 1.0))

	var font := ThemeDB.fallback_font
	if font != null:
		draw_string(font, Vector2(8.0, 17.0), "HAND-DRAWN SKETCH (NO GPS)", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color(0.18, 0.14, 0.10, 1.0))

	var cell_w := 56.0
	var cell_h := 34.0
	var ox := 8.0
	var oy := 23.0

	for rid in ROOM_SLOTS.keys():
		var slot: Vector2i = ROOM_SLOTS[rid]
		var rx := ox + float(slot.x) * (cell_w + 4.0)
		var ry := oy + float(slot.y) * (cell_h + 4.0)
		var rect := Rect2(rx, ry, cell_w, cell_h)
		var is_here := (String(rid) == current_room_id)

		if hand_drawn_map.has(rid):
			var entry: Dictionary = hand_drawn_map[rid]
			var reliable := bool(entry.get("reliable", true))
			var fill := Color(0.78, 0.72, 0.58, 1.0) if reliable else Color(0.68, 0.63, 0.56, 1.0)
			draw_rect(rect, fill, true)
			draw_rect(rect, Color(0.56, 0.14, 0.14, 1.0) if is_here else Color(0.24, 0.19, 0.14, 1.0), false, 1.5 if is_here else 1.0)
			if not reliable:
				draw_line(rect.position + Vector2(3.0, 26.0), rect.position + Vector2(cell_w - 4.0, 22.0), Color(0.36, 0.34, 0.32, 0.55), 3.0)
			if font != null:
				draw_string(font, Vector2(rx + 4.0, ry + 12.0), String(ROOM_SHORT_NAMES.get(rid, rid)), HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color(0.14, 0.11, 0.09, 1.0))
				var tag := "YOU" if is_here else ("OK" if reliable else "SHAKY?")
				var tcol := Color(0.64, 0.10, 0.12, 1.0) if is_here else Color(0.34, 0.28, 0.20, 1.0)
				draw_string(font, Vector2(rx + 4.0, ry + 24.0), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 7, tcol)
		else:
			draw_rect(rect, Color(0.74, 0.69, 0.58, 0.55), true)
			draw_rect(rect, Color(0.56, 0.48, 0.36, 0.65), false, 1.0)
			if font != null:
				var q := "[YOU ?]" if is_here else "   ?"
				draw_string(font, Vector2(rx + 12.0, ry + 20.0), q, HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color(0.46, 0.40, 0.32, 0.90))
