class_name CodebookCardDecor
extends Control
## Draws the diegetic physical pinned-parchment Probate Codebook Index Card aesthetics:
## aged bone-parchment paper, brass push-pin tack, sepia ledger rulings, hand-drawn
## crimson red underlines, embossed crimson Ear/Eye wax seals, smudged graphite pencil fog,
## purple Bluff Key wax seal, and perforated tear-off Passphrase Stubs at the bottom edge.

const CARD_W := 200.0
const CARD_H := 270.0

const PAPER_BASE := Color(0.86, 0.80, 0.68, 1.0)
const PAPER_EDGE := Color(0.75, 0.67, 0.54, 1.0)
const PAPER_SHADOW := Color(0.05, 0.04, 0.04, 0.90)
const RULE_SEPIA := Color(0.48, 0.40, 0.30, 0.82)
const RED_INK := Color(0.74, 0.12, 0.14, 0.95)
const WAX_RED := Color(0.66, 0.11, 0.14, 1.0)
const WAX_RED_HI := Color(0.84, 0.24, 0.24, 1.0)
const WAX_PURPLE := Color(0.42, 0.24, 0.54, 1.0)
const WAX_PURPLE_GLOW := Color(0.68, 0.42, 0.88, 1.0)
const GRAPHITE_FOG := Color(0.42, 0.41, 0.39, 0.32)

var slot_states: Array[Dictionary] = [] # [{y_top, shout_ink, sign_ink, has_fog}]
var bluff_armed: bool = false
var passphrase_used: Array[bool] = [false, false, false]


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2(CARD_W, CARD_H)


func update_card(slots_info: Array[Dictionary], is_bluff_armed: bool, pass_used: Array[bool]) -> void:
	slot_states = slots_info.duplicate(true)
	bluff_armed = is_bluff_armed
	passphrase_used = pass_used.duplicate()
	queue_redraw()


func _draw() -> void:
	# Dark backing behind card margin & torn bottom stubs
	draw_rect(Rect2(0.0, 0.0, CARD_W, CARD_H), Color(0.07, 0.06, 0.06, 1.0))

	# Main parchment body (leaves top 6px for tack head and bottom 30px for tear-off stubs)
	var card_rect := Rect2(4.0, 6.0, CARD_W - 8.0, 228.0)
	draw_rect(Rect2(card_rect.position + Vector2(2.0, 2.0), card_rect.size), PAPER_SHADOW)
	draw_rect(card_rect, PAPER_BASE)
	# Weathered inner paper border
	draw_rect(card_rect, PAPER_EDGE, false, 2.0)
	draw_rect(Rect2(card_rect.position + Vector2(3.0, 3.0), card_rect.size - Vector2(6.0, 6.0)), RULE_SEPIA, false, 1.0)

	# Brass push-pin tack at top-center
	var pin_c := Vector2(CARD_W * 0.5, 8.0)
	draw_circle(pin_c + Vector2(1.5, 2.0), 4.5, Color(0.18, 0.14, 0.10, 0.55))
	draw_circle(pin_c, 4.5, Color(0.62, 0.48, 0.22, 1.0))
	draw_circle(pin_c + Vector2(-1.0, -1.0), 2.5, Color(0.92, 0.78, 0.42, 1.0))

	# Header rule
	draw_line(Vector2(10.0, 34.0), Vector2(CARD_W - 10.0, 34.0), RULE_SEPIA, 1.0)

	# 4 Tactical Slot rulings, red underlines, graphite pencil fog smudges, and crimson wax seals
	for info in slot_states:
		var y0 := float(info.get("y_top", 38.0))
		var s_ink := String(info.get("shout_ink", CodebookLedger.INK_BLACK))
		var v_ink := String(info.get("sign_ink", CodebookLedger.INK_BLACK))
		var has_fog := bool(info.get("has_fog", false))

		# Ruled ledger separator below each slot
		draw_line(Vector2(10.0, y0 + 36.0), Vector2(CARD_W - 10.0, y0 + 36.0), RULE_SEPIA, 1.0)

		if has_fog:
			# Smudged graphite pencil streak behind slot
			draw_rect(Rect2(12.0, y0 + 2.0, 108.0, 13.0), GRAPHITE_FOG)
			draw_line(Vector2(14.0, y0 + 13.0), Vector2(114.0, y0 + 11.0), Color(0.32, 0.32, 0.30, 0.45), 1.0)

		if s_ink == CodebookLedger.INK_RED_UNDERLINE:
			# Hand-drawn crimson ink underline beneath slang callout
			draw_line(Vector2(14.0, y0 + 14.0), Vector2(108.0, y0 + 13.0), RED_INK, 1.5)
			draw_line(Vector2(18.0, y0 + 15.5), Vector2(96.0, y0 + 15.0), Color(RED_INK.r, RED_INK.g, RED_INK.b, 0.65), 1.0)
		elif s_ink == CodebookLedger.INK_BURNED_EAR:
			# Strike-through + embossed red wax Ear seal
			draw_line(Vector2(14.0, y0 + 8.0), Vector2(108.0, y0 + 8.0), RED_INK, 1.5)
			_draw_wax_seal(Vector2(102.0, y0 + 24.0), WAX_RED, WAX_RED_HI, "E")

		if v_ink == CodebookLedger.INK_BURNED_EYE:
			_draw_wax_seal(Vector2(86.0, y0 + 24.0), WAX_RED, WAX_RED_HI, "V")

	# Slot 5: Purple Bluff Key Wax Seal (y = 192..228)
	var seal_col := WAX_PURPLE_GLOW if bluff_armed else WAX_PURPLE
	var seal_hi := Color(0.86, 0.64, 1.0, 1.0) if bluff_armed else Color(0.60, 0.40, 0.72, 1.0)
	_draw_wax_seal(Vector2(21.0, 212.0), seal_col, seal_hi, "K")

	# Slot 6: Perforated Tear-Off Passphrase Stubs (y = 234..265)
	draw_dashed_line(Vector2(6.0, 234.0), Vector2(CARD_W - 6.0, 234.0), RULE_SEPIA, 1.0, 3.0)
	var stub_count := maxi(1, passphrase_used.size())
	var stub_w := (CARD_W - 12.0) / float(stub_count)
	for i in range(stub_count):
		var sx := 6.0 + float(i) * stub_w
		var used := passphrase_used[i] if i < passphrase_used.size() else true
		if not used:
			var stub_rect := Rect2(sx + 1.0, 235.0, stub_w - 2.0, 29.0)
			draw_rect(stub_rect, PAPER_BASE)
			draw_rect(stub_rect, PAPER_EDGE, false, 1.0)
		else:
			# Torn jagged edge stub left behind when Passphrase is spent
			var tear := PackedVector2Array([
				Vector2(sx + 1.0, 235.0),
				Vector2(sx + stub_w - 1.0, 235.0),
				Vector2(sx + stub_w - 4.0, 241.0),
				Vector2(sx + stub_w * 0.5, 238.0),
				Vector2(sx + 5.0, 242.0),
			])
			draw_colored_polygon(tear, PAPER_EDGE)
		if i > 0:
			draw_dashed_line(Vector2(sx, 235.0), Vector2(sx, 264.0), RULE_SEPIA, 1.0, 3.0)


func _draw_wax_seal(center: Vector2, base_col: Color, hi_col: Color, glyph: String) -> void:
	draw_circle(center + Vector2(1.0, 1.0), 7.5, Color(0.15, 0.10, 0.08, 0.45))
	draw_circle(center, 7.5, base_col)
	draw_arc(center, 5.2, 0.0, TAU, 16, hi_col, 1.0)
	if glyph == "E":
		draw_arc(center, 2.5, -PI * 0.6, PI * 0.7, 10, Color(0.98, 0.88, 0.76, 0.9), 1.2)
	elif glyph == "V":
		draw_line(center + Vector2(-3.0, 0.0), center + Vector2(3.0, 0.0), Color(0.98, 0.88, 0.76, 0.9), 1.0)
		draw_circle(center, 1.5, Color(0.98, 0.88, 0.76, 0.9))
	elif glyph == "K":
		draw_circle(center + Vector2(-2.0, 0.0), 2.0, Color(0.94, 0.86, 1.0, 0.9))
		draw_line(center, center + Vector2(4.0, 0.0), Color(0.94, 0.86, 1.0, 0.9), 1.2)
		draw_line(center + Vector2(2.5, 0.0), center + Vector2(2.5, 2.5), Color(0.94, 0.86, 1.0, 0.9), 1.0)
