class_name SpeculatorShopOverlay
extends Control
## Phase 4 480x270 The Factor's Shop Alcove Overlay (UI_WIREFRAMES.md Section 5).
## Pauses enemy patrols while open, explicitly blocks camp/rest/codebook rotation,
## supports finite Salvage + OpSec Intel discount toggles, once-per-visit d20 Haggle
## wired directly to RollTrayOverlay, and optional District Wager acceptance.
## Hard Rule: Zero ScrollContainers and zero numeric Sanity/Nerve/Doubt progress bars.

signal closed()
signal item_purchased(result: Dictionary)
signal haggle_completed(result: Dictionary)
signal wager_accepted(result: Dictionary)

const VIEWPORT_SIZE := Vector2(480.0, 270.0)
const FRAME_POS := Vector2(8.0, 8.0)
const FRAME_SIZE := Vector2(464.0, 254.0)
const MAX_STOCK_ROWS := 6
const MAX_INTEL_ROWS := 3

var shop: SpeculatorShop
var exploration_state: ExplorationState
var d20_resolver: D20Resolver
var event_logger: EventLogger
var codebook: CodebookLedger
var roll_tray_overlay: RollTrayOverlay

var selected_stock_id: String = ""
var selected_intel_types: Array[String] = []
var _wager_cursor: int = 0
var _pending_haggle_stock_id: String = ""
var _status_message: String = "Select stock, toggle Intel leaks, or try 1 d20 Haggle."

var _shop_theme: Theme
var _scrim: ColorRect
var _frame_panel: Panel
var _header_vendor_label: Label
var _header_tier_label: Label
var _header_salvage_label: Label
var _header_pause_label: Label

var _stock_buttons: Array[Button] = []
var _stock_row_ids: Array[String] = []
var _wager_prompt_label: Label
var _wager_reward_label: Label
var _wager_btn: Button
var _wager_cycle_btn: Button

var _inspect_name_label: Label
var _inspect_cost_label: Label
var _inspect_desc_label: Label
var _intel_buttons: Array[Button] = []
var _intel_row_types: Array[String] = []
var _status_label: Label
var _buy_btn: Button
var _haggle_btn: Button
var _leave_btn: Button
var _owns_roll_tray: bool = false


func _ready() -> void:
	custom_minimum_size = VIEWPORT_SIZE
	size = VIEWPORT_SIZE
	z_index = 15
	visible = false
	_build_theme()
	_build_layout()


func open_alcove(
	speculator_shop: SpeculatorShop,
	exp_state: ExplorationState,
	resolver: D20Resolver,
	logger: EventLogger = null,
	external_roll_tray: RollTrayOverlay = null,
	ledger: CodebookLedger = null
) -> void:
	shop = speculator_shop
	exploration_state = exp_state
	d20_resolver = resolver if resolver != null else D20Resolver.new(414)
	event_logger = logger
	codebook = ledger
	selected_intel_types.clear()
	_pending_haggle_stock_id = ""

	if external_roll_tray != null:
		roll_tray_overlay = external_roll_tray
		_owns_roll_tray = false
	elif roll_tray_overlay == null:
		roll_tray_overlay = RollTrayOverlay.new()
		add_child(roll_tray_overlay)
		_owns_roll_tray = true

	if not roll_tray_overlay.check_resolved.is_connected(_on_haggle_roll_resolved):
		roll_tray_overlay.check_resolved.connect(_on_haggle_roll_resolved)

	shop.enter_alcove(exploration_state)
	var stock := shop.get_available_stock()
	selected_stock_id = String(stock[0]["stock_id"]) if not stock.is_empty() else ""
	_status_message = "Patrols paused. Camp & Codebook rotation blocked in Alcove."
	visible = true
	refresh_ui()


func close_alcove() -> void:
	if shop != null:
		shop.leave_alcove(exploration_state)
	visible = false
	closed.emit()


func select_stock(stock_id: String) -> void:
	selected_stock_id = stock_id
	refresh_ui()


func toggle_intel_discount(intel_type: String) -> void:
	if shop == null or shop.sold_intel_flags.has(intel_type):
		return
	if selected_intel_types.has(intel_type):
		selected_intel_types.erase(intel_type)
	else:
		selected_intel_types.append(intel_type)
	refresh_ui()


func buy_selected() -> Dictionary:
	if shop == null or exploration_state == null or selected_stock_id.is_empty():
		return {"ok": false, "reason": "NO_SELECTION"}
	var res := shop.purchase_item(
		selected_stock_id,
		exploration_state,
		selected_intel_types,
		codebook,
		event_logger
	)
	if bool(res.get("ok", false)):
		var leaks: Array = res.get("leaked_intel", [])
		if leaks.is_empty():
			_status_message = "BOUGHT %s (-%d SLV)." % [selected_stock_id, int(res["salvage_paid"])]
		else:
			_status_message = "BOUGHT %s (-%d SLV) | !INTEL LEAKED!" % [selected_stock_id, int(res["salvage_paid"])]
		selected_intel_types.clear()
		item_purchased.emit(res)
	else:
		_status_message = "BLOCKED: %s" % String(res.get("reason", "FAILED")).replace("_", " ")
	refresh_ui()
	return res


func open_haggle_for_selected() -> Dictionary:
	if shop == null or exploration_state == null or selected_stock_id.is_empty():
		return {"ok": false, "reason": "NO_SELECTION"}
	var req := shop.build_haggle_request(selected_stock_id, exploration_state)
	if not bool(req.get("ok", false)):
		_status_message = "HAGGLE BLOCKED: %s" % String(req.get("reason", "")).replace("_", " ")
		refresh_ui()
		return req
	_pending_haggle_stock_id = selected_stock_id
	roll_tray_overlay.open_check(req, d20_resolver, event_logger)
	return req


func accept_displayed_wager() -> Dictionary:
	if shop == null:
		return {"ok": false}
	var wagers := shop.get_district_wagers()
	if wagers.is_empty():
		return {"ok": false}
	var w: Dictionary = wagers[_wager_cursor % wagers.size()]
	var res := shop.accept_wager(String(w["wager_id"]), event_logger)
	if bool(res.get("ok", false)):
		_status_message = "WAGER ACTIVE: %s" % String(w["wager_id"])
		wager_accepted.emit(res)
	refresh_ui()
	return res


func refresh_ui() -> void:
	if shop == null:
		return
	var slv := exploration_state.salvage_count if exploration_state != null else 0
	_header_vendor_label.text = "%s'S TRUNK" % shop.display_name.to_upper()
	_header_tier_label.text = "TIER %d" % shop.current_tier
	_header_salvage_label.text = "SALVAGE: [%02d]" % slv
	_header_pause_label.text = "[PAUSED | NO CAMP]"

	# Stock rows
	var stock := shop.get_available_stock()
	_stock_row_ids.clear()
	for i in range(MAX_STOCK_ROWS):
		var btn := _stock_buttons[i]
		if i >= stock.size():
			btn.visible = false
			_stock_row_ids.append("")
			continue
		var entry: Dictionary = stock[i]
		var sid := String(entry["stock_id"])
		_stock_row_ids.append(sid)
		btn.visible = true
		var is_sel := (sid == selected_stock_id)
		var locked := bool(entry["is_locked"])
		var qty := int(entry["quantity_remaining"])
		var marker := ">" if is_sel else " "
		if locked:
			btn.text = "%s [LOCKED - HAGGLE FAIL] [---]" % marker
			btn.add_theme_stylebox_override("normal", _btn_box(Color(0.24, 0.09, 0.10, 1.0), Color(0.84, 0.26, 0.28, 1.0)))
			btn.add_theme_color_override("font_color", Color(0.98, 0.56, 0.56, 1.0))
		elif qty <= 0:
			btn.text = "%s %s [SOLD OUT]" % [marker, String(entry["display_name"]).left(18)]
			btn.add_theme_stylebox_override("normal", _btn_box(Color(0.12, 0.12, 0.14, 1.0), Color(0.28, 0.28, 0.30, 1.0)))
			btn.add_theme_color_override("font_color", Color(0.50, 0.50, 0.52, 1.0))
		else:
			var cost := int(entry["base_cost"]) - int(entry["haggle_discount"])
			cost = maxi(0, cost)
			var disc_tag := "*" if int(entry["haggle_discount"]) > 0 else ""
			btn.text = "%s %-20s [%d%s SLV]" % [marker, String(entry["display_name"]).left(20), cost, disc_tag]
			btn.add_theme_stylebox_override(
				"normal",
				_btn_box(
					Color(0.24, 0.20, 0.13, 1.0) if is_sel else Color(0.14, 0.14, 0.16, 1.0),
					Color(0.96, 0.80, 0.40, 1.0) if is_sel else Color(0.36, 0.32, 0.24, 1.0)
				)
			)
			btn.add_theme_color_override("font_color", Color(0.98, 0.92, 0.72, 1.0) if is_sel else Color(0.88, 0.84, 0.76, 1.0))

	# Selected item inspection & live cost with Intel Discounts
	var sel_entry := shop.get_stock_entry(selected_stock_id)
	if sel_entry.is_empty():
		_inspect_name_label.text = "NO STOCK SELECTED"
		_inspect_cost_label.text = ""
		_inspect_desc_label.text = ""
		_buy_btn.disabled = true
		_haggle_btn.disabled = true
	else:
		var price := shop.get_effective_cost(selected_stock_id, selected_intel_types)
		var eff_cost := int(price.get("effective_cost", sel_entry["base_cost"]))
		var base_cost := int(sel_entry["base_cost"])
		var locked := bool(sel_entry["is_locked"])
		var qty := int(sel_entry["quantity_remaining"])

		_inspect_name_label.text = String(sel_entry["display_name"])
		if locked:
			_inspect_cost_label.text = "LOCKED UNTIL TIER %d" % mini(3, shop.current_tier + 1)
			_inspect_cost_label.modulate = Color(0.96, 0.36, 0.36, 1.0)
		elif eff_cost < base_cost:
			_inspect_cost_label.text = "COST: %d SLV (WAS %d)" % [eff_cost, base_cost]
			_inspect_cost_label.modulate = Color(0.46, 0.92, 0.56, 1.0)
		else:
			_inspect_cost_label.text = "COST: %d SLV | QTY: %d" % [eff_cost, qty]
			_inspect_cost_label.modulate = Color(0.92, 0.86, 0.68, 1.0)
		_inspect_desc_label.text = String(sel_entry.get("description", ""))

		_buy_btn.text = "[ BUY (%d SLV) ]" % eff_cost
		_buy_btn.disabled = locked or qty <= 0 or slv < eff_cost
		_haggle_btn.text = "[ HAGGLED ]" if shop.haggle_used_this_visit else "[ d20 HAGGLE ]"
		_haggle_btn.disabled = shop.haggle_used_this_visit or locked or qty <= 0

	# Intel Discount checkboxes
	var intel_opts := shop.get_intel_discount_options()
	_intel_row_types.clear()
	for i in range(MAX_INTEL_ROWS):
		var ibtn := _intel_buttons[i]
		if i >= intel_opts.size():
			ibtn.visible = false
			_intel_row_types.append("")
			continue
		var opt: Dictionary = intel_opts[i]
		var itype := String(opt.get("intel_type", ""))
		var disc := int(opt.get("discount_salvage", 1))
		var already_sold := bool(opt.get("already_sold", false))
		var checked := selected_intel_types.has(itype)
		_intel_row_types.append(itype)
		ibtn.visible = true
		ibtn.disabled = already_sold
		if already_sold:
			ibtn.text = "[SOLD] %s" % itype.replace("_", " ").left(18)
			ibtn.add_theme_stylebox_override("normal", _btn_box(Color(0.12, 0.11, 0.12, 1.0), Color(0.32, 0.26, 0.26, 1.0)))
		else:
			var warn := " !" if checked else ""
			ibtn.text = "[%s] %s (-%d)%s" % ["X" if checked else " ", _short_intel(itype), disc, warn]
			ibtn.add_theme_stylebox_override(
				"normal",
				_btn_box(
					Color(0.28, 0.11, 0.12, 1.0) if checked else Color(0.15, 0.14, 0.16, 1.0),
					Color(0.96, 0.36, 0.34, 1.0) if checked else Color(0.46, 0.38, 0.30, 1.0)
				)
			)

	# District Wager card
	var wagers := shop.get_district_wagers()
	var active_w := shop.active_wager
	var has_active := (not active_w.is_empty() and String(active_w.get("status", "")) == SpeculatorShop.WAGER_STATUS_ACTIVE)
	if has_active:
		_wager_prompt_label.text = String(active_w.get("prompt", ""))
		var rew: Dictionary = active_w.get("reward", {})
		_wager_reward_label.text = "REWARD: %s" % String(rew.get("item_id", "")).replace("_", " ")
		_wager_btn.text = "[ WAGER ACTIVE ]"
		_wager_btn.disabled = true
		_wager_cycle_btn.disabled = true
	elif not wagers.is_empty():
		var w: Dictionary = wagers[_wager_cursor % wagers.size()]
		_wager_prompt_label.text = String(w.get("prompt", ""))
		var rew: Dictionary = w.get("reward", {})
		_wager_reward_label.text = "REWARD: %s" % String(rew.get("item_id", "")).replace("_", " ")
		_wager_btn.text = "[ ACCEPT WAGER ]"
		_wager_btn.disabled = false
		_wager_cycle_btn.disabled = false

	_status_label.text = _status_message


func _on_haggle_roll_resolved(result: Dictionary) -> void:
	if _pending_haggle_stock_id.is_empty() or shop == null:
		return
	if String(result.get("trigger_category", "")) != D20Resolver.TRIGGER_SHOP_HAGGLE:
		return
	var target_sid := _pending_haggle_stock_id
	_pending_haggle_stock_id = ""
	var applied := shop.apply_haggle_result(target_sid, result, exploration_state, event_logger)
	var out := String(applied.get("outcome", ""))
	if bool(applied.get("locked_item", false)):
		_status_message = "HAGGLE %s: Latch snapped shut! Locked until Tier %d." % [out, mini(3, shop.current_tier + 1)]
	elif bool(applied.get("leaked_camp_detail", false)):
		_status_message = "HAGGLE %s: -%d SLV, but Factor extracted camp rumor!" % [out, int(applied["discount_granted"])]
	else:
		_status_message = "HAGGLE %s: -%d SLV clean discount!" % [out, int(applied["discount_granted"])]
	haggle_completed.emit(applied)
	refresh_ui()


func _build_theme() -> void:
	_shop_theme = Theme.new()
	_shop_theme.default_font_size = 8
	_shop_theme.set_font_size("font_size", "Button", 7)
	_shop_theme.set_stylebox("normal", "Button", _btn_box(Color(0.16, 0.15, 0.14, 1.0), Color(0.52, 0.44, 0.28, 1.0)))
	_shop_theme.set_stylebox("hover", "Button", _btn_box(Color(0.26, 0.22, 0.16, 1.0), Color(0.96, 0.82, 0.44, 1.0)))
	_shop_theme.set_stylebox("pressed", "Button", _btn_box(Color(0.11, 0.10, 0.10, 1.0), Color(0.98, 0.88, 0.52, 1.0)))
	_shop_theme.set_stylebox("disabled", "Button", _btn_box(Color(0.11, 0.11, 0.12, 0.78), Color(0.26, 0.25, 0.24, 0.78)))
	_shop_theme.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	_shop_theme.set_color("font_color", "Button", Color(0.92, 0.88, 0.78, 1.0))
	_shop_theme.set_color("font_hover_color", "Button", Color(1.0, 0.94, 0.70, 1.0))
	_shop_theme.set_color("font_disabled_color", "Button", Color(0.48, 0.46, 0.44, 1.0))
	theme = _shop_theme


func _build_layout() -> void:
	_scrim = ColorRect.new()
	_scrim.position = Vector2.ZERO
	_scrim.size = VIEWPORT_SIZE
	_scrim.color = Color(0.03, 0.03, 0.05, 0.86)
	_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_scrim)

	_frame_panel = Panel.new()
	_frame_panel.position = FRAME_POS
	_frame_panel.size = FRAME_SIZE
	_frame_panel.clip_contents = true
	_frame_panel.add_theme_stylebox_override("panel", _flat_box(Color(0.10, 0.10, 0.12, 1.0), Color(0.64, 0.52, 0.28, 1.0), 2))
	add_child(_frame_panel)

	var header_bg := ColorRect.new()
	header_bg.position = Vector2(2.0, 2.0)
	header_bg.size = Vector2(FRAME_SIZE.x - 4.0, 22.0)
	header_bg.color = Color(0.16, 0.14, 0.11, 1.0)
	_frame_panel.add_child(header_bg)

	var header_rule := ColorRect.new()
	header_rule.position = Vector2(2.0, 24.0)
	header_rule.size = Vector2(FRAME_SIZE.x - 4.0, 1.0)
	header_rule.color = Color(0.56, 0.46, 0.26, 1.0)
	_frame_panel.add_child(header_rule)

	var col_rule := ColorRect.new()
	col_rule.position = Vector2(264.0, 25.0)
	col_rule.size = Vector2(1.0, FRAME_SIZE.y - 27.0)
	col_rule.color = Color(0.36, 0.30, 0.20, 1.0)
	_frame_panel.add_child(col_rule)

	_header_vendor_label = _make_label("THE FACTOR'S TRUNK", Vector2(8.0, 5.0), Vector2(146.0, 12.0), Color(0.98, 0.88, 0.62, 1.0))
	_frame_panel.add_child(_header_vendor_label)

	_header_tier_label = _make_label("TIER 1", Vector2(158.0, 5.0), Vector2(48.0, 12.0), Color(0.84, 0.82, 0.76, 1.0))
	_frame_panel.add_child(_header_tier_label)

	_header_salvage_label = _make_label("SALVAGE: [02]", Vector2(212.0, 5.0), Vector2(100.0, 12.0), Color(0.98, 0.82, 0.36, 1.0))
	_frame_panel.add_child(_header_salvage_label)

	_header_pause_label = _make_label("[PAUSED | NO CAMP]", Vector2(318.0, 6.0), Vector2(138.0, 12.0), Color(0.95, 0.62, 0.34, 1.0))
	_header_pause_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_header_pause_label.add_theme_font_size_override("font_size", 7)
	_frame_panel.add_child(_header_pause_label)

	# Left Column: Stock Rows + District Wager
	_frame_panel.add_child(_make_label("SAMPLE TRUNK STOCK", Vector2(8.0, 28.0), Vector2(248.0, 11.0), Color(0.84, 0.78, 0.62, 1.0)))

	_stock_buttons.clear()
	for i in range(MAX_STOCK_ROWS):
		var sbtn := _make_button("", Vector2(8.0, 41.0 + float(i) * 19.0), Vector2(248.0, 17.0))
		sbtn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		sbtn.pressed.connect(_on_stock_row_pressed.bind(i))
		_frame_panel.add_child(sbtn)
		_stock_buttons.append(sbtn)

	var wager_rule := ColorRect.new()
	wager_rule.position = Vector2(8.0, 158.0)
	wager_rule.size = Vector2(248.0, 1.0)
	wager_rule.color = Color(0.36, 0.30, 0.20, 1.0)
	_frame_panel.add_child(wager_rule)

	_frame_panel.add_child(_make_label("DISTRICT WAGER (OPTIONAL):", Vector2(8.0, 162.0), Vector2(248.0, 11.0), Color(0.96, 0.78, 0.38, 1.0)))

	_wager_prompt_label = _make_label("", Vector2(8.0, 174.0), Vector2(248.0, 34.0), Color(0.86, 0.84, 0.78, 1.0))
	_wager_prompt_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_wager_prompt_label.add_theme_font_size_override("font_size", 7)
	_frame_panel.add_child(_wager_prompt_label)

	_wager_reward_label = _make_label("", Vector2(8.0, 211.0), Vector2(248.0, 11.0), Color(0.50, 0.90, 0.60, 1.0))
	_frame_panel.add_child(_wager_reward_label)

	_wager_btn = _make_button("[ ACCEPT WAGER ]", Vector2(8.0, 226.0), Vector2(146.0, 16.0))
	_wager_btn.pressed.connect(func() -> void: accept_displayed_wager())
	_frame_panel.add_child(_wager_btn)

	_wager_cycle_btn = _make_button("[ NEXT WAGER ]", Vector2(158.0, 226.0), Vector2(98.0, 16.0))
	_wager_cycle_btn.pressed.connect(_on_next_wager_pressed)
	_frame_panel.add_child(_wager_cycle_btn)

	# Right Column: Inspect + Intel Discounts + Actions
	_frame_panel.add_child(_make_label("INSPECT & PAYMENT", Vector2(272.0, 28.0), Vector2(184.0, 11.0), Color(0.84, 0.78, 0.62, 1.0)))

	var inspect_box := Panel.new()
	inspect_box.position = Vector2(272.0, 41.0)
	inspect_box.size = Vector2(184.0, 72.0)
	inspect_box.add_theme_stylebox_override("panel", _flat_box(Color(0.13, 0.13, 0.15, 1.0), Color(0.36, 0.32, 0.24, 1.0), 1))
	_frame_panel.add_child(inspect_box)

	_inspect_name_label = _make_label("", Vector2(5.0, 4.0), Vector2(174.0, 11.0), Color(0.98, 0.90, 0.66, 1.0))
	_inspect_name_label.clip_text = true
	inspect_box.add_child(_inspect_name_label)

	_inspect_cost_label = _make_label("", Vector2(5.0, 16.0), Vector2(174.0, 11.0), Color(0.92, 0.86, 0.68, 1.0))
	inspect_box.add_child(_inspect_cost_label)

	_inspect_desc_label = _make_label("", Vector2(5.0, 29.0), Vector2(174.0, 40.0), Color(0.82, 0.80, 0.76, 1.0))
	_inspect_desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_inspect_desc_label.add_theme_font_size_override("font_size", 7)
	inspect_box.add_child(_inspect_desc_label)

	_frame_panel.add_child(_make_label("INTEL DISCOUNT (OPSEC LEAK):", Vector2(272.0, 117.0), Vector2(184.0, 11.0), Color(0.95, 0.56, 0.42, 1.0)))

	_intel_buttons.clear()
	for i in range(MAX_INTEL_ROWS):
		var ibtn := _make_button("", Vector2(272.0, 130.0 + float(i) * 18.0), Vector2(184.0, 16.0))
		ibtn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		ibtn.pressed.connect(_on_intel_row_pressed.bind(i))
		_frame_panel.add_child(ibtn)
		_intel_buttons.append(ibtn)

	_status_label = _make_label("", Vector2(272.0, 186.0), Vector2(184.0, 22.0), Color(0.96, 0.84, 0.44, 1.0))
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.add_theme_font_size_override("font_size", 7)
	_frame_panel.add_child(_status_label)

	_buy_btn = _make_button("[ BUY ]", Vector2(272.0, 210.0), Vector2(88.0, 15.0))
	_buy_btn.pressed.connect(func() -> void: buy_selected())
	_frame_panel.add_child(_buy_btn)

	_haggle_btn = _make_button("[ d20 HAGGLE ]", Vector2(364.0, 210.0), Vector2(92.0, 15.0))
	_haggle_btn.pressed.connect(func() -> void: open_haggle_for_selected())
	_frame_panel.add_child(_haggle_btn)

	_leave_btn = _make_button("[ LEAVE ALCOVE ]", Vector2(272.0, 228.0), Vector2(184.0, 15.0))
	_leave_btn.pressed.connect(close_alcove)
	_frame_panel.add_child(_leave_btn)


func _on_stock_row_pressed(idx: int) -> void:
	if idx >= 0 and idx < _stock_row_ids.size() and not _stock_row_ids[idx].is_empty():
		select_stock(_stock_row_ids[idx])


func _on_intel_row_pressed(idx: int) -> void:
	if idx >= 0 and idx < _intel_row_types.size() and not _intel_row_types[idx].is_empty():
		toggle_intel_discount(_intel_row_types[idx])


func _on_next_wager_pressed() -> void:
	_wager_cursor += 1
	refresh_ui()


func _short_intel(itype: String) -> String:
	match itype:
		"NEXT_TARGET_WARD":
			return "Leak Next Ward"
		"RIVAL_CAMP_COORDINATES":
			return "Leak Rival Camp"
		"COPY_FRESH_DIALECT_DECK":
			return "Copy Dialect Deck"
		_:
			return itype.replace("_", " ").left(16)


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
	lbl.theme = _shop_theme
	lbl.text = text_val
	lbl.position = pos
	lbl.size = sz
	lbl.set_deferred("size", sz)
	lbl.modulate = col
	return lbl


func _make_button(text_val: String, pos: Vector2, sz: Vector2) -> Button:
	var btn := Button.new()
	btn.theme = _shop_theme
	btn.clip_text = true
	btn.text = text_val
	btn.position = pos
	btn.size = sz
	btn.set_deferred("size", sz)
	return btn
