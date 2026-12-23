class_name RollTrayOverlay
extends Control
## Phase 3 480x270 Diegetic d20 Risk Check Roll Tray Overlay (UI_WIREFRAMES.md Section 4).
## Displays transparent target DC, color-coded Modifier Stack chips, interactive Push Your Luck
## toggles with live odds updates, pixel icosahedron d20 tray, and Four-Tier outcome bands.
## Hard Rule: Never displays numeric Sanity/Nerve/Doubt progress bars or ScrollContainers.

signal check_resolved(result: Dictionary)
signal cancelled()

const VIEWPORT_SIZE := Vector2(480.0, 270.0)
const CARD_POS := Vector2(62.0, 33.0)
const CARD_SIZE := Vector2(356.0, 204.0)
const MAX_VISIBLE_CHIPS := 5
const MAX_PUSH_SLOTS := 2

var _resolver: D20Resolver
var _event_logger: EventLogger
var _request: Dictionary = {}
var _current_preview: Dictionary = {}
var _last_result: Dictionary = {}
var _is_resolved: bool = false

var _overlay_theme: Theme
var _scrim: ColorRect
var _card_panel: Panel
var _title_label: Label
var _dc_label: Label
var _trigger_label: Label
var _net_mod_label: Label
var _chip_panels: Array[Panel] = []
var _chip_labels: Array[Label] = []
var _push_buttons: Array[Button] = []
var _push_cost_labels: Array[Label] = []
var _push_ids: Array[String] = []
var _die_tray: D20DieTray
var _band_labels: Dictionary = {} # outcome_const -> Label
var _result_banner_label: Label
var _roll_btn: Button
var _cancel_btn: Button


func _ready() -> void:
	custom_minimum_size = VIEWPORT_SIZE
	size = VIEWPORT_SIZE
	z_index = 20
	visible = false
	_build_theme()
	_build_layout()


func open_check(request: Dictionary, resolver: D20Resolver, event_logger: EventLogger = null) -> void:
	_resolver = resolver if resolver != null else D20Resolver.new(1337)
	_event_logger = event_logger
	_request = request.duplicate(true)
	_last_result = {}
	_is_resolved = false
	visible = true
	_refresh_preview()


func close_overlay() -> void:
	visible = false


func get_current_preview() -> Dictionary:
	return _current_preview.duplicate(true)


func get_last_result() -> Dictionary:
	return _last_result.duplicate(true)


func is_resolved() -> bool:
	return _is_resolved


func toggle_push_option(push_id: String) -> Dictionary:
	if _is_resolved or _request.is_empty():
		return _current_preview.duplicate(true)
	var currently_selected := false
	for opt in _request.get("push_options", []):
		if typeof(opt) == TYPE_DICTIONARY and String(opt.get("id", "")) == push_id:
			currently_selected = bool(opt.get("selected", false))
			break
	_request = D20Resolver.set_push_option_selected(_request, push_id, not currently_selected)
	_refresh_preview()
	return _current_preview.duplicate(true)


func commit_roll(forced_roll: int = -1) -> Dictionary:
	if _is_resolved:
		return _last_result.duplicate(true)
	if _resolver == null:
		_resolver = D20Resolver.new(1337)
	_last_result = _resolver.resolve(_request, forced_roll, _event_logger)
	_is_resolved = true
	_apply_resolved_visuals()
	check_resolved.emit(_last_result.duplicate(true))
	return _last_result.duplicate(true)


func _build_theme() -> void:
	_overlay_theme = Theme.new()
	_overlay_theme.default_font_size = 8
	_overlay_theme.set_font_size("font_size", "Button", 7)
	_overlay_theme.set_stylebox("normal", "Button", _btn_box(Color(0.18, 0.17, 0.15, 1.0), Color(0.56, 0.46, 0.28, 1.0)))
	_overlay_theme.set_stylebox("hover", "Button", _btn_box(Color(0.28, 0.24, 0.18, 1.0), Color(0.96, 0.82, 0.42, 1.0)))
	_overlay_theme.set_stylebox("pressed", "Button", _btn_box(Color(0.12, 0.11, 0.10, 1.0), Color(0.98, 0.88, 0.52, 1.0)))
	_overlay_theme.set_stylebox("disabled", "Button", _btn_box(Color(0.12, 0.12, 0.13, 0.70), Color(0.28, 0.26, 0.24, 0.70)))
	_overlay_theme.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	_overlay_theme.set_color("font_color", "Button", Color(0.94, 0.90, 0.80, 1.0))
	_overlay_theme.set_color("font_hover_color", "Button", Color(1.0, 0.95, 0.70, 1.0))
	_overlay_theme.set_color("font_disabled_color", "Button", Color(0.46, 0.44, 0.42, 1.0))
	theme = _overlay_theme


func _build_layout() -> void:
	_scrim = ColorRect.new()
	_scrim.position = Vector2.ZERO
	_scrim.size = VIEWPORT_SIZE
	_scrim.color = Color(0.03, 0.03, 0.05, 0.78)
	_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_scrim)

	_card_panel = Panel.new()
	_card_panel.position = CARD_POS
	_card_panel.size = CARD_SIZE
	_card_panel.clip_contents = true
	_card_panel.add_theme_stylebox_override("panel", _flat_box(Color(0.11, 0.11, 0.13, 1.0), Color(0.68, 0.56, 0.30, 1.0), 2))
	add_child(_card_panel)

	# Header band
	var header_bg := ColorRect.new()
	header_bg.position = Vector2(2.0, 2.0)
	header_bg.size = Vector2(CARD_SIZE.x - 4.0, 30.0)
	header_bg.color = Color(0.16, 0.14, 0.12, 1.0)
	_card_panel.add_child(header_bg)

	var header_rule := ColorRect.new()
	header_rule.position = Vector2(2.0, 32.0)
	header_rule.size = Vector2(CARD_SIZE.x - 4.0, 1.0)
	header_rule.color = Color(0.56, 0.46, 0.25, 1.0)
	_card_panel.add_child(header_rule)

	var col_rule := ColorRect.new()
	col_rule.position = Vector2(186.0, 33.0)
	col_rule.size = Vector2(1.0, CARD_SIZE.y - 35.0)
	col_rule.color = Color(0.36, 0.31, 0.20, 1.0)
	_card_panel.add_child(col_rule)

	_title_label = _make_label("RISK CHECK", Vector2(8.0, 4.0), Vector2(340.0, 12.0), Color(0.98, 0.90, 0.66, 1.0))
	_title_label.clip_text = true
	_card_panel.add_child(_title_label)

	_dc_label = _make_label("TARGET DC: 14", Vector2(8.0, 17.0), Vector2(110.0, 12.0), Color(0.90, 0.86, 0.76, 1.0))
	_card_panel.add_child(_dc_label)

	_trigger_label = _make_label("[GAMBLE]", Vector2(118.0, 17.0), Vector2(130.0, 12.0), Color(0.72, 0.68, 0.58, 1.0))
	_trigger_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_card_panel.add_child(_trigger_label)

	_net_mod_label = _make_label("NET MOD: +0", Vector2(252.0, 17.0), Vector2(96.0, 12.0), Color(0.48, 0.90, 0.58, 1.0))
	_net_mod_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_card_panel.add_child(_net_mod_label)

	# Left Column: Modifier Stack chips
	_card_panel.add_child(_make_label("MODIFIER STACK", Vector2(8.0, 36.0), Vector2(172.0, 11.0), Color(0.84, 0.78, 0.62, 1.0)))

	_chip_panels.clear()
	_chip_labels.clear()
	for i in range(MAX_VISIBLE_CHIPS):
		var cy := 49.0 + float(i) * 13.0
		var chip := Panel.new()
		chip.position = Vector2(8.0, cy)
		chip.size = Vector2(172.0, 12.0)
		chip.add_theme_stylebox_override("panel", _flat_box(Color(0.15, 0.15, 0.18, 1.0), Color(0.32, 0.32, 0.36, 1.0), 1))
		_card_panel.add_child(chip)

		var lbl := _make_label("", Vector2(4.0, 0.0), Vector2(164.0, 11.0), Color(0.92, 0.90, 0.86, 1.0))
		lbl.clip_text = true
		chip.add_child(lbl)

		_chip_panels.append(chip)
		_chip_labels.append(lbl)

	var push_rule := ColorRect.new()
	push_rule.position = Vector2(8.0, 118.0)
	push_rule.size = Vector2(172.0, 1.0)
	push_rule.color = Color(0.32, 0.28, 0.20, 1.0)
	_card_panel.add_child(push_rule)

	_card_panel.add_child(_make_label("PUSH YOUR LUCK (BUY ODDS):", Vector2(8.0, 121.0), Vector2(172.0, 11.0), Color(0.96, 0.76, 0.34, 1.0)))

	_push_buttons.clear()
	_push_cost_labels.clear()
	for i in range(MAX_PUSH_SLOTS):
		var py := 135.0 + float(i) * 29.0
		var pbtn := _make_button("", Vector2(8.0, py), Vector2(172.0, 14.0))
		pbtn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		pbtn.pressed.connect(_on_push_slot_pressed.bind(i))
		_card_panel.add_child(pbtn)

		var plbl := _make_label("", Vector2(12.0, py + 15.0), Vector2(168.0, 11.0), Color(0.92, 0.52, 0.38, 1.0))
		plbl.clip_text = true
		_card_panel.add_child(plbl)

		_push_buttons.append(pbtn)
		_push_cost_labels.append(plbl)

	# Right Column: Pixel d20 Die Tray + Outcome Bands + Roll/Esc Buttons
	_die_tray = D20DieTray.new()
	_die_tray.position = Vector2(194.0, 38.0)
	_card_panel.add_child(_die_tray)

	_result_banner_label = _make_label("OUTCOME BANDS:", Vector2(194.0, 117.0), Vector2(154.0, 11.0), Color(0.84, 0.78, 0.62, 1.0))
	_result_banner_label.clip_text = true
	_card_panel.add_child(_result_banner_label)

	var band_defs := [
		{"key": D20Resolver.OUTCOME_CRITICAL_SUCCESS, "y": 129.0, "col": Color(1.0, 0.86, 0.34, 1.0)},
		{"key": D20Resolver.OUTCOME_CLEAN_SUCCESS, "y": 141.0, "col": Color(0.46, 0.90, 0.56, 1.0)},
		{"key": D20Resolver.OUTCOME_COSTLY_SUCCESS, "y": 153.0, "col": Color(0.98, 0.68, 0.26, 1.0)},
		{"key": D20Resolver.OUTCOME_HARD_FAIL, "y": 165.0, "col": Color(0.94, 0.34, 0.34, 1.0)},
	]
	for bd in band_defs:
		var bl := _make_label("", Vector2(194.0, float(bd["y"])), Vector2(154.0, 11.0), bd["col"])
		bl.clip_text = true
		_card_panel.add_child(bl)
		_band_labels[String(bd["key"])] = bl

	_roll_btn = _make_button("[ ROLL d20 ]", Vector2(194.0, 180.0), Vector2(96.0, 16.0))
	_roll_btn.pressed.connect(_on_roll_btn_pressed)
	_card_panel.add_child(_roll_btn)

	_cancel_btn = _make_button("[ ESC ]", Vector2(294.0, 180.0), Vector2(54.0, 16.0))
	_cancel_btn.pressed.connect(_on_cancel_btn_pressed)
	_card_panel.add_child(_cancel_btn)


func _refresh_preview() -> void:
	if _resolver == null:
		_resolver = D20Resolver.new(1337)
	_current_preview = _resolver.preview_odds(_request)

	var title_txt := String(_request.get("title", _request.get("check_id", "RISK CHECK"))).replace("_", " ")
	_title_label.text = "RISK CHECK: %s" % title_txt
	var target_dc := int(_current_preview.get("target_dc", 10))
	var net_mod := int(_current_preview.get("net_modifier", 0))
	var mod_sign := "+" if net_mod >= 0 else ""

	_dc_label.text = "TARGET DC: %d" % target_dc
	_trigger_label.text = "[%s]" % _short_trigger(String(_request.get("trigger_category", "")))
	_net_mod_label.text = "NET MOD: %s%d" % [mod_sign, net_mod]
	_net_mod_label.modulate = Color(0.46, 0.92, 0.58, 1.0) if net_mod >= 0 else Color(0.95, 0.38, 0.36, 1.0)

	# Render color-coded Modifier Stack chips (buffs first, then debuffs)
	var all_mods: Array[Dictionary] = []
	for b in _current_preview.get("buffs", []):
		if typeof(b) == TYPE_DICTIONARY:
			all_mods.append(b)
	for d in _current_preview.get("debuffs", []):
		if typeof(d) == TYPE_DICTIONARY:
			all_mods.append(d)

	for i in range(MAX_VISIBLE_CHIPS):
		var chip := _chip_panels[i]
		var lbl := _chip_labels[i]
		if all_mods.is_empty():
			if i == 0:
				chip.visible = true
				chip.add_theme_stylebox_override("panel", _flat_box(Color(0.15, 0.15, 0.18, 1.0), Color(0.32, 0.32, 0.36, 1.0), 1))
				lbl.text = "[=] +0 NO MODIFIERS"
				lbl.modulate = Color(0.72, 0.72, 0.74, 1.0)
			else:
				chip.visible = false
			continue

		if i >= all_mods.size():
			chip.visible = false
			continue

		chip.visible = true
		if i == MAX_VISIBLE_CHIPS - 1 and all_mods.size() > MAX_VISIBLE_CHIPS:
			var rem_sum := 0
			for j in range(i, all_mods.size()):
				rem_sum += int(all_mods[j].get("value", 0))
			var rs := "+" if rem_sum >= 0 else ""
			var is_pos := rem_sum >= 0
			chip.add_theme_stylebox_override("panel", _chip_style("BUFF" if is_pos else "DEBUFF"))
			lbl.text = "[%s] %s%d (%d MORE)" % ["+" if is_pos else "-", rs, rem_sum, all_mods.size() - i]
			lbl.modulate = Color(0.68, 0.96, 0.74, 1.0) if is_pos else Color(0.98, 0.62, 0.62, 1.0)
		else:
			var entry: Dictionary = all_mods[i]
			var val := int(entry.get("value", 0))
			var mtype := String(entry.get("type", "BUFF" if val >= 0 else "DEBUFF"))
			var src := String(entry.get("source", "")).replace("_", " ")
			var vs := "+" if val >= 0 else ""
			var badge := "!" if mtype == "PUSH_BUFF" else ("+" if val >= 0 else "-")
			chip.add_theme_stylebox_override("panel", _chip_style(mtype))
			lbl.text = "[%s] %s%d %s" % [badge, vs, val, src]
			if mtype == "PUSH_BUFF":
				lbl.modulate = Color(1.0, 0.88, 0.48, 1.0)
			elif val >= 0:
				lbl.modulate = Color(0.68, 0.96, 0.74, 1.0)
			else:
				lbl.modulate = Color(0.98, 0.62, 0.62, 1.0)

	# Render Push Your Luck interactive toggle buttons
	_push_ids.clear()
	var pushes: Array = _request.get("push_options", [])
	for i in range(MAX_PUSH_SLOTS):
		var pbtn := _push_buttons[i]
		var plbl := _push_cost_labels[i]
		if i < pushes.size() and typeof(pushes[i]) == TYPE_DICTIONARY:
			var opt: Dictionary = pushes[i]
			var pid := String(opt.get("id", "PUSH_%d" % i))
			var bonus := int(opt.get("bonus", 0))
			var selected := bool(opt.get("selected", false))
			var ctype := String(opt.get("cost_type", "ROOM_EXPOSURE"))
			var cval := int(opt.get("cost_value", 1))
			_push_ids.append(pid)
			pbtn.visible = true
			pbtn.disabled = _is_resolved
			pbtn.text = "[%s] +%d %s" % ["X" if selected else " ", bonus, pid.replace("_", " ")]
			pbtn.add_theme_stylebox_override(
				"normal",
				_btn_box(
					Color(0.30, 0.23, 0.11, 1.0) if selected else Color(0.16, 0.16, 0.18, 1.0),
					Color(0.96, 0.78, 0.34, 1.0) if selected else Color(0.46, 0.40, 0.28, 1.0)
				)
			)
			plbl.visible = true
			plbl.text = "COST: %s" % _format_cost(ctype, cval)
		else:
			_push_ids.append("")
			pbtn.visible = false
			plbl.visible = false

	# Update Outcome Bands + live probabilities
	var bands: Dictionary = _current_preview.get("total_bands", {})
	var probs: Dictionary = _current_preview.get("probabilities", {})
	var crit_min := int(bands.get("critical_min_total", target_dc + 5))
	var clean_min := int(bands.get("clean_min_total", target_dc))
	var costly_min := int(bands.get("costly_min_total", target_dc - 3))
	var fail_max := int(bands.get("hard_fail_max_total", target_dc - 4))

	_result_banner_label.text = "OUTCOME BANDS (LIVE):"
	_result_banner_label.modulate = Color(0.84, 0.78, 0.62, 1.0)
	_set_band_line(D20Resolver.OUTCOME_CRITICAL_SUCCESS, "%d+ CRIT    (%d%%)" % [crit_min, _pct(probs, D20Resolver.OUTCOME_CRITICAL_SUCCESS)], false)
	_set_band_line(D20Resolver.OUTCOME_CLEAN_SUCCESS, "%d-%d CLEAN  (%d%%)" % [clean_min, crit_min - 1, _pct(probs, D20Resolver.OUTCOME_CLEAN_SUCCESS)], false)
	_set_band_line(D20Resolver.OUTCOME_COSTLY_SUCCESS, "%d-%d COSTLY (%d%%)" % [costly_min, clean_min - 1, _pct(probs, D20Resolver.OUTCOME_COSTLY_SUCCESS)], false)
	_set_band_line(D20Resolver.OUTCOME_HARD_FAIL, "<=%d FAIL   (%d%%)" % [fail_max, _pct(probs, D20Resolver.OUTCOME_HARD_FAIL)], false)

	_die_tray.reset_tray(target_dc, net_mod)
	_roll_btn.text = "[ ROLL d20 ]"
	_cancel_btn.disabled = false


func _apply_resolved_visuals() -> void:
	for pbtn in _push_buttons:
		pbtn.disabled = true
	_die_tray.set_result(_last_result)

	var out := String(_last_result.get("outcome", ""))
	var bands: Dictionary = _current_preview.get("total_bands", {})
	var target_dc := int(_last_result.get("target_dc", 10))
	var crit_min := int(bands.get("critical_min_total", target_dc + 5))
	var clean_min := int(bands.get("clean_min_total", target_dc))
	var costly_min := int(bands.get("costly_min_total", target_dc - 3))
	var fail_max := int(bands.get("hard_fail_max_total", target_dc - 4))

	var banner_suffix := ""
	if out == D20Resolver.OUTCOME_COSTLY_SUCCESS:
		var cp: Dictionary = _last_result.get("costly_penalty", {})
		if not cp.is_empty():
			banner_suffix = " (%s)" % _format_cost(String(cp.get("cost_type", "")), int(cp.get("cost_value", 1)))
	_result_banner_label.text = "%s%s" % [out.replace("_", " "), banner_suffix]
	_result_banner_label.modulate = _die_tray._outcome_color()

	_set_band_line(D20Resolver.OUTCOME_CRITICAL_SUCCESS, "%d+ CRIT" % crit_min, out == D20Resolver.OUTCOME_CRITICAL_SUCCESS)
	_set_band_line(D20Resolver.OUTCOME_CLEAN_SUCCESS, "%d-%d CLEAN" % [clean_min, crit_min - 1], out == D20Resolver.OUTCOME_CLEAN_SUCCESS)
	_set_band_line(D20Resolver.OUTCOME_COSTLY_SUCCESS, "%d-%d COSTLY" % [costly_min, clean_min - 1], out == D20Resolver.OUTCOME_COSTLY_SUCCESS)
	_set_band_line(D20Resolver.OUTCOME_HARD_FAIL, "<=%d HARD FAIL" % fail_max, out == D20Resolver.OUTCOME_HARD_FAIL)

	_roll_btn.text = "[ CONTINUE ]"
	_cancel_btn.disabled = true


func _set_band_line(outcome_key: String, text_val: String, is_winner: bool) -> void:
	if not _band_labels.has(outcome_key):
		return
	var lbl: Label = _band_labels[outcome_key]
	if is_winner:
		lbl.text = "> %s <" % text_val
		lbl.modulate.a = 1.0
	else:
		lbl.text = "  %s" % text_val
		lbl.modulate.a = 0.45 if _is_resolved else 0.92


func _on_push_slot_pressed(slot_idx: int) -> void:
	if slot_idx < 0 or slot_idx >= _push_ids.size():
		return
	var pid := _push_ids[slot_idx]
	if not pid.is_empty():
		toggle_push_option(pid)


func _on_roll_btn_pressed() -> void:
	if _is_resolved:
		close_overlay()
	else:
		commit_roll(-1)


func _on_cancel_btn_pressed() -> void:
	if _is_resolved:
		return
	close_overlay()
	cancelled.emit()


func _pct(probs: Dictionary, key: String) -> int:
	return int(round(float(probs.get(key, 0.0)) * 100.0))


func _short_trigger(trigger: String) -> String:
	match trigger:
		D20Resolver.TRIGGER_COMBAT_IMPROVISATION:
			return "COMBAT IMPRV"
		D20Resolver.TRIGGER_EXPLORATION_GAMBLE:
			return "EXPLORE GAMBLE"
		D20Resolver.TRIGGER_OPSEC_SOCIAL:
			return "OPSEC SOCIAL"
		D20Resolver.TRIGGER_SHOP_HAGGLE:
			return "FACTOR HAGGLE"
		D20Resolver.TRIGGER_NAMING_DISRUPTION:
			return "NAMING RITE"
		_:
			return trigger.left(14)


func _format_cost(cost_type: String, cost_value: int) -> String:
	match cost_type:
		"ROOM_EXPOSURE":
			return "+%d EXPOSURE" % cost_value
		"DROP_REAR_GAZE":
			return "DROP REAR GAZE"
		"DOUBT_SPIKE":
			return "COMPANION DOUBT SPIKE"
		_:
			return "%s (%d)" % [cost_type.replace("_", " "), cost_value]


func _chip_style(mod_type: String) -> StyleBoxFlat:
	match mod_type:
		"PUSH_BUFF":
			return _flat_box(Color(0.24, 0.18, 0.08, 1.0), Color(0.92, 0.72, 0.28, 1.0), 1)
		"DEBUFF":
			return _flat_box(Color(0.24, 0.10, 0.11, 1.0), Color(0.76, 0.26, 0.28, 1.0), 1)
		_:
			return _flat_box(Color(0.10, 0.22, 0.14, 1.0), Color(0.32, 0.72, 0.42, 1.0), 1)


func _flat_box(bg: Color, border: Color, border_w: int = 1) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	return sb


func _btn_box(bg: Color, border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.content_margin_left = 3.0
	sb.content_margin_right = 3.0
	sb.content_margin_top = 0.0
	sb.content_margin_bottom = 0.0
	return sb


func _make_label(text_val: String, pos: Vector2, sz: Vector2, col: Color) -> Label:
	var lbl := Label.new()
	lbl.theme = _overlay_theme
	lbl.text = text_val
	lbl.position = pos
	lbl.size = sz
	lbl.modulate = col
	return lbl


func _make_button(text_val: String, pos: Vector2, sz: Vector2) -> Button:
	var btn := Button.new()
	btn.theme = _overlay_theme
	btn.clip_text = true
	btn.text = text_val
	btn.position = pos
	btn.size = sz
	btn.set_deferred("size", sz)
	return btn
