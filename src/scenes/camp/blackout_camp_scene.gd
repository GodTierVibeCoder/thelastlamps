class_name BlackoutCampScene
extends Control
## Phase 5 480x270 Pixel-Art Blackout Camp Screen (UI_WIREFRAMES.md Section 3).
## Top Half:    Live 460x92 CampDioramaView showing Aseprite pixel-art characters around the camp
##              environment (Lock-Keeper's Booth masonry, shuttered lantern, COLD vs LAMP volumetric
##              lighting, archway threat eyes, and watch/pair/sleep/light_doze poses).
## Bottom Half: Zero-scroll 3-Panel OpSec Deck (Watch Roster | Parchment Codebook Card | Debrief Log).
## Hard Rule:   Zero ScrollContainers and zero numeric Sanity/Nerve/Doubt progress bars.

signal camp_broken(summary: Dictionary)

const VIEWPORT_SIZE := Vector2(480.0, 270.0)
const FRAME_POS := Vector2(6.0, 6.0)
const FRAME_SIZE := Vector2(468.0, 258.0)

var camp_engine: CampEngine
var exploration_state: ExplorationState
var codebook: CodebookLedger
var event_logger: EventLogger

var selected_author_id: String = "COMPANION_A"
var _last_camp_message: String = "Assign Watch Roster, resolve Debriefs, or rotate Codebook."

var _dark_theme: Theme
var _paper_theme: Theme

var diorama_view: CampDioramaView

var _header_shifts_label: Label
var _header_noise_label: Label
var _posture_btn: Button

var _roster_rows: Array[Dictionary] = [] # [{portrait, role_btn, unit_id}]
var _run_watch_btn: Button
var _sleep_summary_label: Label
var _break_camp_btn: Button

var _slot_rows: Dictionary = {}          # slot_id -> {panel, text_lbl, cyc_btn, pen_btn}
var _bluff_status_label: Label
var _pass_status_label: Label
var _coin_mem_btn: Button
var _tear_card_btn: Button
var _drill_btn: Button
var _author_hint_label: Label

var _debrief_header_label: Label
var _debrief_body_label: Label
var _own_call_btn: Button
var _cross_exam_btn: Button
var _cut_short_btn: Button
var _camp_log_label: Label


func _ready() -> void:
	custom_minimum_size = VIEWPORT_SIZE
	size = VIEWPORT_SIZE
	z_index = 14
	visible = false
	_build_themes()
	_build_layout()


func open_camp(
	exp_state: ExplorationState,
	ledger: CodebookLedger,
	logger: EventLogger = null
) -> Dictionary:
	exploration_state = exp_state
	codebook = ledger
	event_logger = logger if logger != null else EventLogger.new()
	camp_engine = CampEngine.new(exploration_state, codebook, event_logger)

	var res := camp_engine.start_camp()
	if not bool(res.get("ok", false)):
		return res

	selected_author_id = exploration_state.protagonist_id
	for uid in exploration_state.party_order:
		if uid != exploration_state.protagonist_id:
			selected_author_id = uid
			break

	var leaked_warn := ""
	if exploration_state.has_sold_intel(SpeculatorShop.INTEL_HAGGLE_CAMP_LEAK) or exploration_state.has_sold_intel("RIVAL_CAMP_COORDINATES"):
		leaked_warn = " !CAMP LEAKED!"
	_last_camp_message = "3-Shift Camp open.%s" % leaked_warn
	visible = true
	refresh_ui()
	return res


func run_watch_shift() -> Dictionary:
	if camp_engine == null:
		return {"ok": false}
	var res := camp_engine.execute_watch_shift()
	if bool(res.get("ok", false)):
		var parts: PackedStringArray = []
		var ur: Dictionary = res.get("unit_results", {})
		for uid_var in ur.keys():
			var uid := String(uid_var)
			var out := String(ur[uid_var].get("outcome", ""))
			parts.append("%s:%s" % [_short_unit(uid), _short_outcome(out)])
		_last_camp_message = "Shift %d: %s" % [int(res["shift_number"]), " ".join(parts)]
	else:
		_last_camp_message = "Watch blocked: %s" % String(res.get("reason", ""))
	refresh_ui()
	return res


func trigger_debrief(mode: String, options: Dictionary = {}) -> Dictionary:
	if camp_engine == null:
		return {"ok": false}
	var resolved_opts: Dictionary = options.duplicate(true)
	if mode == CampEngine.DEBRIEF_CROSS_EXAMINE and not resolved_opts.has("cited_evidence_id"):
		var evs := event_logger.query_by_type(EventLogger.EVT_EVIDENCE_LOGGED)
		if not evs.is_empty():
			resolved_opts["cited_evidence_id"] = String(evs[evs.size() - 1]["payload"].get("evidence_id", ""))
	var res := camp_engine.resolve_debrief(0, mode, resolved_opts)
	if bool(res.get("ok", false)):
		_last_camp_message = "Debrief %s (+%d Noise)." % [mode.replace("_", " "), int(res.get("noise_added", 0))]
	else:
		_last_camp_message = "Debrief blocked: %s" % String(res.get("reason", ""))
	refresh_ui()
	return res


func trigger_codebook_cycle(slot_id: String) -> Dictionary:
	if camp_engine == null:
		return {"ok": false}
	var res := camp_engine.rotate_cycle_slot(slot_id)
	if bool(res.get("ok", false)):
		_last_camp_message = "Cycled %s -> PENCIL_FOG." % slot_id
	refresh_ui()
	return res


func trigger_codebook_authorship(slot_id: String, author_id: String = "") -> Dictionary:
	if camp_engine == null:
		return {"ok": false}
	var resolved := author_id if not author_id.is_empty() else selected_author_id
	var res := camp_engine.rotate_assign_authorship(slot_id, resolved)
	if bool(res.get("ok", false)):
		_last_camp_message = "%s authored %s (0 Fog)." % [_short_unit(resolved), slot_id]
	refresh_ui()
	return res


func trigger_tear_card() -> Dictionary:
	if camp_engine == null:
		return {"ok": false}
	var res := camp_engine.rotate_tear_card()
	if bool(res.get("ok", false)):
		_last_camp_message = "Tore Codebook card! Fogged."
	refresh_ui()
	return res


func trigger_vocal_drill() -> Dictionary:
	if camp_engine == null:
		return {"ok": false}
	var res := camp_engine.run_vocal_drill_shift()
	if bool(res.get("ok", false)):
		_last_camp_message = "Drill cleared %d fog (+2 Noise)." % int(res["cleared_fog_entries"])
	else:
		_last_camp_message = "Drill blocked: %s" % String(res.get("reason", ""))
	refresh_ui()
	return res


func trigger_coin_memory(candidate_index: int = 0) -> Dictionary:
	if camp_engine == null:
		return {"ok": false}
	var res := camp_engine.mint_coin_memory_passphrase(candidate_index)
	if bool(res.get("ok", false)):
		var slip: Dictionary = res["slip"]
		_last_camp_message = "Minted Pass (%s)." % String(slip.get("source_event_id", "")).left(12)
	else:
		_last_camp_message = "No room sightings logged."
	refresh_ui()
	return res


func finish_and_break_camp() -> Dictionary:
	if camp_engine == null:
		return {"ok": false}
	var summary := camp_engine.break_camp()
	visible = false
	camp_broken.emit(summary)
	return summary


func refresh_ui() -> void:
	if camp_engine == null or exploration_state == null:
		return
	var cs := camp_engine.camp_state

	var shift_badges: PackedStringArray = []
	for i in range(1, CampState.MAX_SHIFTS + 1):
		shift_badges.append("[%d]" % i if i <= cs.shifts_remaining else "[.]")
	_header_shifts_label.text = "SHIFTS: %s" % " ".join(shift_badges)
	_header_noise_label.text = "NOISE:%d  EXP:+%d" % [cs.camp_noise, cs.exposure_gained]
	_posture_btn.text = "POSTURE: [COLD]" if cs.posture == CampState.POSTURE_COLD_CAMP else "POSTURE: [LAMP]"

	# Update Live Pixel-Art Camp Environment & Character Sprites!
	diorama_view.update_diorama(exploration_state, cs, exploration_state.current_room_id.replace("_", " "))

	# Col 1: Watch Roster rows
	for i in range(_roster_rows.size()):
		var row: Dictionary = _roster_rows[i]
		var ptok: CampPortraitToken = row["portrait"]
		var rbtn: Button = row["role_btn"]
		if i >= exploration_state.party_order.size():
			ptok.visible = false
			rbtn.visible = false
			continue
		var uid := exploration_state.party_order[i]
		row["unit_id"] = uid
		ptok.unit_id = uid
		ptok.visible = true
		rbtn.visible = true

		var is_sel_author := (uid == selected_author_id)
		ptok.text = "*%s" % _short_unit(uid) if is_sel_author else _short_unit(uid)
		var role := String(cs.watch_roster.get(uid, CampState.ROLE_SLEEP))
		rbtn.text = "-> %s" % _short_role(role)

	_run_watch_btn.disabled = cs.shifts_remaining <= 0
	var sleep_lines: PackedStringArray = []
	for uid in exploration_state.party_order:
		if cs.sleep_outcomes.has(uid):
			sleep_lines.append("%s:%s" % [_short_unit(uid), _short_outcome(String(cs.sleep_outcomes[uid]))])
	_sleep_summary_label.text = "Drag portrait -> Codebook slot for Pen." if sleep_lines.is_empty() else " ".join(sleep_lines)

	# Col 2: Codebook Card (Parchment)
	if codebook != null:
		var idx := 1
		for slot_id in CodebookLedger.TACTICAL_SLOTS:
			var sr: Dictionary = _slot_rows[slot_id]
			var lbl: Label = sr["text_lbl"]
			var slot_data := codebook.get_slot(slot_id)
			var s_ink := String(slot_data.get("shout_ink", CodebookLedger.INK_BLACK))
			var fog_cnt := (slot_data.get("fog_unit_ids", []) as Array).size()
			var stamp := _slot_stamp(s_ink, fog_cnt)
			lbl.text = "[%d] %-5s %s" % [idx, slot_id, stamp]
			lbl.modulate = Color(0.68, 0.10, 0.12, 1.0) if (s_ink == CodebookLedger.INK_BURNED_EAR or s_ink == CodebookLedger.INK_RED_UNDERLINE) else Color(0.16, 0.13, 0.10, 1.0)
			idx += 1

		var bk_fog := codebook.get_fog_units(CodebookLedger.SLOT_BLUFF_KEY).size()
		_bluff_status_label.text = "[5] BLF:%s" % ("FOG" if bk_fog > 0 else "OK")
		var unused_p := codebook.get_unused_passphrase_count()
		var dots := ""
		for _p in range(unused_p):
			dots += "[o]"
		if dots.is_empty():
			dots = "[0]"
		_pass_status_label.text = "[6] %s" % dots

	var candidates := camp_engine.get_coin_memory_candidates()
	_coin_mem_btn.disabled = candidates.is_empty()
	_drill_btn.disabled = cs.shifts_remaining <= 0
	_author_hint_label.text = "PEN: %s" % _short_unit(selected_author_id)

	# Col 3: Debrief Log
	var pend := cs.pending_debriefs
	_debrief_header_label.text = "DEBRIEF LOG (%d)" % pend.size()
	if pend.is_empty():
		_debrief_body_label.text = "No Friction queued.\nParty holds discipline."
		_own_call_btn.disabled = true
		_cross_exam_btn.disabled = true
		_cut_short_btn.disabled = true
	else:
		var top: Dictionary = pend[0]
		var pl: Dictionary = top.get("payload", {})
		var cause := String(pl.get("cause_code", top.get("event_type", "FRICTION"))).replace("_", " ")
		var subj := _short_unit(String(pl.get("subject_unit_id", top.get("actor_id", ""))))
		_debrief_body_label.text = "> %s\nSubject: %s" % [cause, subj]
		_own_call_btn.disabled = cs.shifts_remaining <= 0
		_cross_exam_btn.disabled = cs.shifts_remaining <= 0
		_cut_short_btn.disabled = false

	_camp_log_label.text = _last_camp_message


func _build_themes() -> void:
	_dark_theme = Theme.new()
	_dark_theme.default_font_size = 8
	_dark_theme.set_font_size("font_size", "Button", 7)
	_dark_theme.set_stylebox("normal", "Button", _btn_box(Color(0.16, 0.16, 0.19, 1.0), Color(0.50, 0.42, 0.28, 1.0)))
	_dark_theme.set_stylebox("hover", "Button", _btn_box(Color(0.26, 0.23, 0.17, 1.0), Color(0.96, 0.82, 0.42, 1.0)))
	_dark_theme.set_stylebox("pressed", "Button", _btn_box(Color(0.10, 0.10, 0.12, 1.0), Color(0.98, 0.88, 0.50, 1.0)))
	_dark_theme.set_stylebox("disabled", "Button", _btn_box(Color(0.11, 0.11, 0.13, 0.72), Color(0.26, 0.25, 0.24, 0.72)))
	_dark_theme.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	_dark_theme.set_color("font_color", "Button", Color(0.92, 0.88, 0.78, 1.0))
	_dark_theme.set_color("font_hover_color", "Button", Color(1.0, 0.94, 0.68, 1.0))
	_dark_theme.set_color("font_disabled_color", "Button", Color(0.46, 0.45, 0.44, 1.0))

	_paper_theme = Theme.new()
	_paper_theme.default_font_size = 8
	_paper_theme.set_font_size("font_size", "Button", 7)
	_paper_theme.set_stylebox("normal", "Button", _btn_box(Color(0.74, 0.67, 0.54, 1.0), Color(0.40, 0.32, 0.22, 1.0)))
	_paper_theme.set_stylebox("hover", "Button", _btn_box(Color(0.90, 0.84, 0.70, 1.0), Color(0.66, 0.14, 0.14, 1.0)))
	_paper_theme.set_stylebox("pressed", "Button", _btn_box(Color(0.64, 0.56, 0.44, 1.0), Color(0.18, 0.14, 0.10, 1.0)))
	_paper_theme.set_stylebox("disabled", "Button", _btn_box(Color(0.78, 0.73, 0.64, 0.65), Color(0.56, 0.50, 0.40, 0.65)))
	_paper_theme.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	_paper_theme.set_color("font_color", "Button", Color(0.14, 0.12, 0.10, 1.0))
	_paper_theme.set_color("font_hover_color", "Button", Color(0.58, 0.08, 0.10, 1.0))
	_paper_theme.set_color("font_disabled_color", "Button", Color(0.50, 0.45, 0.38, 1.0))
	theme = _dark_theme


func _build_layout() -> void:
	var scrim := ColorRect.new()
	scrim.position = Vector2.ZERO
	scrim.size = VIEWPORT_SIZE
	scrim.color = Color(0.03, 0.03, 0.05, 0.90)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(scrim)

	var frame := Panel.new()
	frame.position = FRAME_POS
	frame.size = FRAME_SIZE
	frame.clip_contents = true
	frame.add_theme_stylebox_override("panel", _flat_box(Color(0.09, 0.09, 0.11, 1.0), Color(0.64, 0.52, 0.28, 1.0), 2))
	add_child(frame)

	# Header band (y = 0..23)
	var hbg := ColorRect.new()
	hbg.position = Vector2(2.0, 2.0)
	hbg.size = Vector2(FRAME_SIZE.x - 4.0, 21.0)
	hbg.color = Color(0.15, 0.13, 0.11, 1.0)
	frame.add_child(hbg)

	var hrule := ColorRect.new()
	hrule.position = Vector2(2.0, 23.0)
	hrule.size = Vector2(FRAME_SIZE.x - 4.0, 1.0)
	hrule.color = Color(0.54, 0.44, 0.24, 1.0)
	frame.add_child(hrule)

	frame.add_child(_make_label("BLACKOUT CAMP", Vector2(8.0, 5.0), Vector2(106.0, 12.0), Color(0.98, 0.88, 0.62, 1.0), _dark_theme))

	_header_shifts_label = _make_label("SHIFTS: [1] [2] [3]", Vector2(118.0, 5.0), Vector2(126.0, 12.0), Color(0.94, 0.86, 0.52, 1.0), _dark_theme)
	frame.add_child(_header_shifts_label)

	_header_noise_label = _make_label("NOISE:0  EXP:+0", Vector2(246.0, 6.0), Vector2(104.0, 12.0), Color(0.86, 0.78, 0.64, 1.0), _dark_theme)
	_header_noise_label.add_theme_font_size_override("font_size", 7)
	frame.add_child(_header_noise_label)

	_posture_btn = _make_button("POSTURE: [COLD]", Vector2(354.0, 4.0), Vector2(106.0, 15.0), _dark_theme)
	_posture_btn.pressed.connect(func() -> void:
		if camp_engine != null:
			camp_engine.toggle_posture()
			refresh_ui()
	)
	frame.add_child(_posture_btn)

	# TOP PIXEL-ART CAMP DIORAMA (x = 4, y = 25, w = 460, h = 92)
	diorama_view = CampDioramaView.new()
	diorama_view.position = Vector2(4.0, 25.0)
	frame.add_child(diorama_view)

	# Brass divider between Camp Diorama and 3-Panel OpSec Deck (y = 118)
	var mid_rule := ColorRect.new()
	mid_rule.position = Vector2(2.0, 118.0)
	mid_rule.size = Vector2(FRAME_SIZE.x - 4.0, 1.0)
	mid_rule.color = Color(0.54, 0.44, 0.24, 1.0)
	frame.add_child(mid_rule)

	var div1 := ColorRect.new()
	div1.position = Vector2(155.0, 119.0)
	div1.size = Vector2(1.0, FRAME_SIZE.y - 121.0)
	div1.color = Color(0.34, 0.29, 0.20, 1.0)
	frame.add_child(div1)

	var div2 := ColorRect.new()
	div2.position = Vector2(320.0, 119.0)
	div2.size = Vector2(1.0, FRAME_SIZE.y - 121.0)
	div2.color = Color(0.34, 0.29, 0.20, 1.0)
	frame.add_child(div2)

	# COL 1: WATCH ROSTER (x = 4..154, y = 120..254)
	var wr_hdr := _make_label("WATCH ROSTER", Vector2(8.0, 121.0), Vector2(142.0, 10.0), Color(0.88, 0.80, 0.62, 1.0), _dark_theme)
	wr_hdr.add_theme_font_size_override("font_size", 7)
	frame.add_child(wr_hdr)

	_roster_rows.clear()
	for i in range(3):
		var ry := 133.0 + float(i) * 19.0
		var ptok := CampPortraitToken.new()
		ptok.theme = _dark_theme
		ptok.clip_text = true
		ptok.position = Vector2(8.0, ry)
		ptok.size = Vector2(54.0, 16.0)
		ptok.set_deferred("size", Vector2(54.0, 16.0))
		ptok.token_selected.connect(func(uid: String) -> void:
			selected_author_id = uid
			refresh_ui()
		)
		frame.add_child(ptok)

		var rbtn := _make_button("-> SLEEP", Vector2(64.0, ry), Vector2(86.0, 16.0), _dark_theme)
		rbtn.pressed.connect(_on_cycle_watch_role.bind(i))
		frame.add_child(rbtn)

		_roster_rows.append({"portrait": ptok, "role_btn": rbtn, "unit_id": ""})

	_run_watch_btn = _make_button("[ RUN WATCH SHIFT ]", Vector2(8.0, 192.0), Vector2(142.0, 15.0), _dark_theme)
	_run_watch_btn.pressed.connect(func() -> void: run_watch_shift())
	frame.add_child(_run_watch_btn)

	_sleep_summary_label = _make_label("", Vector2(8.0, 209.0), Vector2(142.0, 23.0), Color(0.74, 0.88, 0.76, 1.0), _dark_theme)
	_sleep_summary_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sleep_summary_label.add_theme_font_size_override("font_size", 7)
	frame.add_child(_sleep_summary_label)

	_break_camp_btn = _make_button("[ BREAK CAMP ]", Vector2(8.0, 234.0), Vector2(142.0, 16.0), _dark_theme)
	_break_camp_btn.pressed.connect(func() -> void: finish_and_break_camp())
	frame.add_child(_break_camp_btn)

	# COL 2: PHYSICAL PARCHMENT CODEBOOK CARD (x = 158..318, y = 121..253, h = 132)
	var paper := Panel.new()
	paper.position = Vector2(158.0, 121.0)
	paper.size = Vector2(160.0, 132.0)
	paper.theme = _paper_theme
	paper.add_theme_stylebox_override("panel", _flat_box(Color(0.84, 0.78, 0.66, 1.0), Color(0.46, 0.38, 0.26, 1.0), 1))
	frame.add_child(paper)

	var cb_hdr := _make_label("CODEBOOK", Vector2(5.0, 2.0), Vector2(68.0, 10.0), Color(0.16, 0.13, 0.10, 1.0), _paper_theme)
	cb_hdr.add_theme_font_size_override("font_size", 7)
	paper.add_child(cb_hdr)

	_author_hint_label = _make_label("PEN: COMP_A", Vector2(74.0, 2.0), Vector2(80.0, 10.0), Color(0.36, 0.24, 0.14, 1.0), _paper_theme)
	_author_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_author_hint_label.add_theme_font_size_override("font_size", 7)
	paper.add_child(_author_hint_label)

	_slot_rows.clear()
	var sy := 15.0
	for slot_id in CodebookLedger.TACTICAL_SLOTS:
		var srow := CampCodebookSlotRow.new()
		srow.slot_id = slot_id
		srow.position = Vector2(4.0, sy)
		srow.size = Vector2(152.0, 17.0)
		srow.add_theme_stylebox_override("panel", _flat_box(Color(0.80, 0.74, 0.61, 1.0), Color(0.54, 0.46, 0.34, 1.0), 1))
		srow.author_dropped.connect(func(sid: String, aid: String) -> void: trigger_codebook_authorship(sid, aid))
		paper.add_child(srow)

		var slbl := _make_label("", Vector2(3.0, 2.0), Vector2(92.0, 12.0), Color(0.16, 0.13, 0.10, 1.0), _paper_theme)
		slbl.add_theme_font_size_override("font_size", 7)
		srow.add_child(slbl)

		var cbtn := _make_button("CYC", Vector2(96.0, 2.0), Vector2(25.0, 13.0), _paper_theme)
		cbtn.pressed.connect(func() -> void: trigger_codebook_cycle(slot_id))
		srow.add_child(cbtn)

		var pbtn := _make_button("PEN", Vector2(123.0, 2.0), Vector2(25.0, 13.0), _paper_theme)
		pbtn.pressed.connect(func() -> void: trigger_codebook_authorship(slot_id))
		srow.add_child(pbtn)

		_slot_rows[slot_id] = {"panel": srow, "text_lbl": slbl, "cyc_btn": cbtn, "pen_btn": pbtn}
		sy += 19.0

	_bluff_status_label = _make_label("[5] BLF:OK", Vector2(5.0, 93.0), Vector2(54.0, 11.0), Color(0.32, 0.16, 0.44, 1.0), _paper_theme)
	_bluff_status_label.add_theme_font_size_override("font_size", 7)
	paper.add_child(_bluff_status_label)

	_pass_status_label = _make_label("[6] [o][o]", Vector2(58.0, 93.0), Vector2(60.0, 11.0), Color(0.16, 0.13, 0.10, 1.0), _paper_theme)
	_pass_status_label.add_theme_font_size_override("font_size", 7)
	paper.add_child(_pass_status_label)

	_coin_mem_btn = _make_button("COIN", Vector2(120.0, 92.0), Vector2(36.0, 13.0), _paper_theme)
	_coin_mem_btn.pressed.connect(func() -> void: trigger_coin_memory(0))
	paper.add_child(_coin_mem_btn)

	_tear_card_btn = _make_button("TEAR CARD", Vector2(5.0, 110.0), Vector2(73.0, 16.0), _paper_theme)
	_tear_card_btn.pressed.connect(func() -> void: trigger_tear_card())
	paper.add_child(_tear_card_btn)

	_drill_btn = _make_button("DRILL -1S", Vector2(82.0, 110.0), Vector2(73.0, 16.0), _paper_theme)
	_drill_btn.pressed.connect(func() -> void: trigger_vocal_drill())
	paper.add_child(_drill_btn)

	# COL 3: DEBRIEF LOG (x = 322..464, y = 120..254)
	_debrief_header_label = _make_label("DEBRIEF LOG (0)", Vector2(324.0, 121.0), Vector2(136.0, 10.0), Color(0.88, 0.80, 0.62, 1.0), _dark_theme)
	_debrief_header_label.add_theme_font_size_override("font_size", 7)
	frame.add_child(_debrief_header_label)

	var dbox := Panel.new()
	dbox.position = Vector2(324.0, 133.0)
	dbox.size = Vector2(136.0, 38.0)
	dbox.add_theme_stylebox_override("panel", _flat_box(Color(0.13, 0.13, 0.16, 1.0), Color(0.42, 0.36, 0.26, 1.0), 1))
	frame.add_child(dbox)

	_debrief_body_label = _make_label("", Vector2(4.0, 3.0), Vector2(128.0, 32.0), Color(0.92, 0.88, 0.78, 1.0), _dark_theme)
	_debrief_body_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_debrief_body_label.add_theme_font_size_override("font_size", 7)
	dbox.add_child(_debrief_body_label)

	_own_call_btn = _make_button("[ OWN THE CALL ]", Vector2(324.0, 174.0), Vector2(136.0, 14.0), _dark_theme)
	_own_call_btn.pressed.connect(func() -> void: trigger_debrief(CampEngine.DEBRIEF_OWN_THE_CALL))
	frame.add_child(_own_call_btn)

	_cross_exam_btn = _make_button("[ CROSS-EXAMINE ]", Vector2(324.0, 190.0), Vector2(136.0, 14.0), _dark_theme)
	_cross_exam_btn.pressed.connect(func() -> void: trigger_debrief(CampEngine.DEBRIEF_CROSS_EXAMINE))
	frame.add_child(_cross_exam_btn)

	_cut_short_btn = _make_button("[ CUT IT SHORT ]", Vector2(324.0, 206.0), Vector2(136.0, 14.0), _dark_theme)
	_cut_short_btn.pressed.connect(func() -> void: trigger_debrief(CampEngine.DEBRIEF_CUT_IT_SHORT))
	frame.add_child(_cut_short_btn)

	_camp_log_label = _make_label("", Vector2(324.0, 223.0), Vector2(136.0, 28.0), Color(0.96, 0.84, 0.44, 1.0), _dark_theme)
	_camp_log_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_camp_log_label.add_theme_font_size_override("font_size", 7)
	frame.add_child(_camp_log_label)


func _on_cycle_watch_role(row_idx: int) -> void:
	if camp_engine == null or row_idx >= _roster_rows.size():
		return
	var uid := String(_roster_rows[row_idx].get("unit_id", ""))
	if uid.is_empty():
		return
	var cur := String(camp_engine.camp_state.watch_roster.get(uid, CampState.ROLE_SLEEP))
	var order: Array[String] = [CampState.ROLE_SLEEP, CampState.ROLE_PAIRED_WATCH, CampState.ROLE_SOLO_WATCH]
	var next_role := order[(order.find(cur) + 1) % order.size()]
	var res := camp_engine.assign_watch_role(uid, next_role)
	if not bool(res.get("ok", false)):
		_last_camp_message = "%s: %s" % [_short_unit(uid), String(res.get("reason", ""))]
	refresh_ui()


func _short_unit(uid: String) -> String:
	match uid:
		"PROTAGONIST":
			return "PROTAG"
		"COMPANION_A":
			return "COMP_A"
		"COMPANION_B":
			return "COMP_B"
		_:
			return uid.left(6)


func _short_role(role: String) -> String:
	match role:
		CampState.ROLE_SOLO_WATCH:
			return "WATCH"
		CampState.ROLE_PAIRED_WATCH:
			return "PAIR"
		_:
			return "SLEEP"


func _short_outcome(out: String) -> String:
	match out:
		"RESTED_SLEEP":
			return "RESTED"
		"LIGHT_DOZE":
			return "DOZE"
		CampState.ROLE_PAIRED_WATCH:
			return "ANCHOR"
		CampState.ROLE_SOLO_WATCH:
			return "WATCH"
		_:
			return out.left(6)


func _slot_stamp(ink: String, fog_cnt: int) -> String:
	if ink == CodebookLedger.INK_BURNED_EAR:
		return "(EAR!)"
	if ink == CodebookLedger.INK_RED_UNDERLINE:
		return "(RED)"
	if fog_cnt > 0:
		return "(FOG)"
	return "(OK)"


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
	sb.content_margin_left = 2.0
	sb.content_margin_right = 2.0
	sb.content_margin_top = 0.0
	sb.content_margin_bottom = 0.0
	return sb


func _make_label(text_val: String, pos: Vector2, sz: Vector2, col: Color, target_theme: Theme) -> Label:
	var lbl := Label.new()
	lbl.theme = target_theme
	lbl.text = text_val
	lbl.position = pos
	lbl.size = sz
	lbl.set_deferred("size", sz)
	lbl.modulate = col
	return lbl


func _make_button(text_val: String, pos: Vector2, sz: Vector2, target_theme: Theme) -> Button:
	var btn := Button.new()
	btn.theme = target_theme
	btn.clip_text = true
	btn.text = text_val
	btn.position = pos
	btn.size = sz
	btn.set_deferred("size", sz)
	return btn
