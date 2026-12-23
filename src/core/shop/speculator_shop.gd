class_name SpeculatorShop
extends RefCounted
## Pure headless Phase 4 Speculator Shop ("The Factor") simulation core.
## Implements patrol-pausing Alcove rules (blocking camp/codebook rotation),
## finite Salvage + OpSec Intel discounts (writing into floor rumor graph & EventLogger),
## once-per-visit d20 Haggle (CLEAN discount, COSTLY camp leak, HARD_FAIL lock until next tier),
## District Wager acceptance, Tier Escalation, and Fallen Lead Fallout Stock.
## Zero Node/UI imports and zero hardcoded item/lore prose (loaded from /data/shop_stock.json).

const INTEL_HAGGLE_CAMP_LEAK := "FACTOR_HAGGLE_CAMP_LEAK"

const WAGER_STATUS_ACTIVE := "ACTIVE"
const WAGER_STATUS_WON := "WON"
const WAGER_STATUS_LOST := "LOST"

var game_data: GameData
var shop_config: Dictionary = {}
var vendor_id: String = "THE_FACTOR"
var display_name: String = ""

var current_tier: int = 1
var avatars_defeated: int = 0
var anchors_touched: int = 0
var in_alcove: bool = false
var haggle_used_this_visit: bool = false

var locked_item_ids: Array[String] = []
var haggle_discounts: Dictionary = {}     # stock_id -> int salvage discount for current visit
var visit_bonus_discount: int = 0
var fallout_stock_ids: Array[String] = [] # lead_ids injected into fallout stock
var wager_reward_stock_ids: Array[String] = [] # stock_ids unlocked via won District Wagers
var sold_intel_flags: Array[String] = []
var active_wager: Dictionary = {}

var _catalog: Dictionary = {}             # stock_id -> metadata dict
var _remaining_stock: Dictionary = {}     # stock_id -> int quantity


func _init(data_store: GameData) -> void:
	game_data = data_store
	if game_data != null:
		shop_config = game_data.get_shop_config()
	vendor_id = String(shop_config.get("vendor_id", "THE_FACTOR"))
	display_name = String(shop_config.get("display_name", vendor_id))
	_init_tier_stock(1)


func enter_alcove(exploration_state: ExplorationState) -> Dictionary:
	in_alcove = true
	haggle_used_this_visit = false
	haggle_discounts.clear()
	if exploration_state != null:
		exploration_state.patrols_paused_in_alcove = true
	return {
		"ok": true,
		"vendor_id": vendor_id,
		"current_tier": current_tier,
		"patrols_paused": true,
		"allows_camp_or_codebook_rotation": false,
	}


func leave_alcove(exploration_state: ExplorationState) -> Dictionary:
	in_alcove = false
	if exploration_state != null:
		exploration_state.patrols_paused_in_alcove = false
	return {"ok": true, "patrols_paused": false}


func can_camp_or_rotate_codebook() -> bool:
	var rules: Dictionary = shop_config.get("alcove_rules", {})
	return bool(rules.get("allows_camp_or_codebook_rotation", false))


func attempt_camp_or_rotation() -> Dictionary:
	if not can_camp_or_rotate_codebook():
		return {
			"ok": false,
			"reason": "ALCOVE_BLOCKS_CAMP_AND_ROTATION",
		}
	return {"ok": true}


func get_available_stock() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	for stock_id_var in _catalog.keys():
		var stock_id := String(stock_id_var)
		var entry: Dictionary = _catalog[stock_id]
		var unlocked_special := bool(entry.get("is_fallout", false)) or bool(entry.get("is_wager_reward", false))
		if int(entry["tier_number"]) > current_tier and not unlocked_special:
			continue
		var copy: Dictionary = entry.duplicate(true)
		copy["quantity_remaining"] = int(_remaining_stock.get(stock_id, 0))
		copy["is_locked"] = locked_item_ids.has(stock_id)
		copy["haggle_discount"] = int(haggle_discounts.get(stock_id, 0))
		list.append(copy)
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ta := int(a["tier_number"])
		var tb := int(b["tier_number"])
		if ta != tb:
			return ta < tb
		return int(a["order_idx"]) < int(b["order_idx"])
	)
	return list


func get_stock_entry(stock_id: String) -> Dictionary:
	if not _catalog.has(stock_id):
		return {}
	var entry: Dictionary = _catalog[stock_id].duplicate(true)
	entry["quantity_remaining"] = int(_remaining_stock.get(stock_id, 0))
	entry["is_locked"] = locked_item_ids.has(stock_id)
	entry["haggle_discount"] = int(haggle_discounts.get(stock_id, 0))
	return entry


func is_item_locked(stock_id: String) -> bool:
	return locked_item_ids.has(stock_id)


func get_intel_discount_options() -> Array[Dictionary]:
	var options: Array[Dictionary] = []
	for raw in shop_config.get("intel_trade_discounts", []):
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var copy: Dictionary = raw.duplicate(true)
		var itype := String(copy.get("intel_type", ""))
		copy["already_sold"] = sold_intel_flags.has(itype)
		options.append(copy)
	return options


func get_effective_cost(stock_id: String, selected_intel_types: Array[String] = []) -> Dictionary:
	if not _catalog.has(stock_id):
		return {"ok": false, "reason": "UNKNOWN_STOCK_ID"}
	var entry: Dictionary = _catalog[stock_id]
	var base_cost := int(entry["base_cost"])
	var haggle_disc := int(haggle_discounts.get(stock_id, 0))
	var intel_disc := 0
	var applied_intel: Array[String] = []

	for itype in selected_intel_types:
		if sold_intel_flags.has(itype) or applied_intel.has(itype):
			continue
		var disc_val := _get_intel_discount_value(itype)
		if disc_val > 0:
			intel_disc += disc_val
			applied_intel.append(itype)

	var total_disc := haggle_disc + visit_bonus_discount + intel_disc
	var final_cost := maxi(0, base_cost - total_disc)
	return {
		"ok": true,
		"stock_id": stock_id,
		"base_cost": base_cost,
		"haggle_discount": haggle_disc,
		"visit_bonus_discount": visit_bonus_discount,
		"intel_discount": intel_disc,
		"applied_intel_types": applied_intel,
		"effective_cost": final_cost,
	}


func purchase_item(
	stock_id: String,
	exploration_state: ExplorationState,
	selected_intel_types: Array[String] = [],
	codebook: CodebookLedger = null,
	event_logger: EventLogger = null
) -> Dictionary:
	if not _catalog.has(stock_id):
		return {"ok": false, "reason": "UNKNOWN_STOCK_ID"}
	var entry: Dictionary = _catalog[stock_id]
	var unlocked_special := bool(entry.get("is_fallout", false)) or bool(entry.get("is_wager_reward", false))
	if int(entry["tier_number"]) > current_tier and not unlocked_special:
		return {"ok": false, "reason": "TIER_NOT_UNLOCKED"}
	if is_item_locked(stock_id):
		return {"ok": false, "reason": "ITEM_LOCKED_BY_HAGGLE_FAIL"}
	var qty := int(_remaining_stock.get(stock_id, 0))
	if qty <= 0:
		return {"ok": false, "reason": "OUT_OF_STOCK"}

	var price := get_effective_cost(stock_id, selected_intel_types)
	var final_cost := int(price["effective_cost"])
	if exploration_state.salvage_count < final_cost:
		return {
			"ok": false,
			"reason": "INSUFFICIENT_SALVAGE",
			"required": final_cost,
			"available": exploration_state.salvage_count,
		}

	exploration_state.salvage_count -= final_cost
	_remaining_stock[stock_id] = qty - 1
	visit_bonus_discount = 0

	# Record every OpSec Intel leak into sold_intel_flags, floor rumor graph, and EventLogger!
	var leaked_intel: Array[String] = []
	var codebook_slot_clocked := ""
	for itype_var in price["applied_intel_types"]:
		var itype := String(itype_var)
		_record_intel_leak(itype, exploration_state, event_logger, {"purchased_stock_id": stock_id})
		leaked_intel.append(itype)
		if itype == "COPY_FRESH_DIALECT_DECK" and codebook != null:
			codebook.record_shout_exposure(CodebookLedger.SLOT_HOLD, 1, 2, 0)
			codebook_slot_clocked = CodebookLedger.SLOT_HOLD

	# Deliver item / deck / passphrase / dossier into ExplorationState
	var kind := String(entry["kind"])
	match kind:
		"ITEM":
			var iid := String(entry["item_id"])
			var uses := _resolve_item_uses(iid)
			exploration_state.add_item(iid, uses)
		"DECK":
			exploration_state.unlock_deck(String(entry["deck_unlock_id"]))
		"PASSPHRASE_REFILL":
			exploration_state.passphrase_bonus_slips += int(entry.get("passphrase_slip_refill", 2))
		"MORTAL_NAME_DOSSIER":
			var target_name := String(entry.get("mortal_name_dossier", "UNKNOWN_AVATAR"))
			if not exploration_state.known_mortal_names.has(target_name):
				exploration_state.known_mortal_names.append(target_name)

	if event_logger != null:
		event_logger.record(
			"SHOP_PURCHASE",
			exploration_state.protagonist_id,
			{
				"vendor_id": vendor_id,
				"stock_id": stock_id,
				"salvage_paid": final_cost,
				"leaked_intel": leaked_intel,
			}
		)

	return {
		"ok": true,
		"stock_id": stock_id,
		"kind": kind,
		"salvage_paid": final_cost,
		"remaining_salvage": exploration_state.salvage_count,
		"quantity_remaining": int(_remaining_stock[stock_id]),
		"leaked_intel": leaked_intel,
		"codebook_slot_clocked": codebook_slot_clocked,
	}


func build_haggle_request(
	stock_id: String,
	exploration_state: ExplorationState
) -> Dictionary:
	if haggle_used_this_visit:
		return {"ok": false, "reason": "HAGGLE_ALREADY_USED_THIS_VISIT"}
	if not _catalog.has(stock_id):
		return {"ok": false, "reason": "UNKNOWN_STOCK_ID"}
	if is_item_locked(stock_id):
		return {"ok": false, "reason": "ITEM_LOCKED_BY_HAGGLE_FAIL"}
	if int(_remaining_stock.get(stock_id, 0)) <= 0:
		return {"ok": false, "reason": "OUT_OF_STOCK"}

	var rules: Dictionary = shop_config.get("haggle_rules", {})
	var base_dc := int(rules.get("base_dc", 14))
	var comp_bonuses: Dictionary = rules.get("companion_bonuses", {})
	var low_nerve_pen := int(rules.get("low_nerve_penalty", -2))

	var mods: Array[Dictionary] = []
	var has_low_nerve := false
	var added_broker_bonus := false

	if exploration_state != null:
		for uid in exploration_state.party_order:
			var u := exploration_state.get_party_unit(uid)
			if u == null or not u.is_alive:
				continue
			var profile_uid := String(u.profile_data.get("unit_id", uid))
			if not added_broker_bonus:
				if comp_bonuses.has(profile_uid):
					mods.append(D20Resolver.make_modifier("BROKER_COMPANION_%s" % profile_uid, int(comp_bonuses[profile_uid])))
					added_broker_bonus = true
				elif comp_bonuses.has(uid):
					mods.append(D20Resolver.make_modifier("BROKER_COMPANION_%s" % uid, int(comp_bonuses[uid])))
					added_broker_bonus = true
			var psych := exploration_state.psychology.get_profile(uid)
			if psych != null and (psych.nerve_hidden >= CompanionPsychology.NERVE_ACUTE_THRESHOLD or not psych.active_nerve_states.is_empty()):
				has_low_nerve = true
		if has_low_nerve:
			mods.append(D20Resolver.make_modifier("LOW_PARTY_NERVE", low_nerve_pen))
		if exploration_state.has_item("CHIPPED_BONE_DIE"):
			mods.append(D20Resolver.make_modifier("CHIPPED_BONE_DIE", 2))

	var entry: Dictionary = _catalog[stock_id]
	return {
		"ok": true,
		"check_id": "FACTOR_HAGGLE_%s" % stock_id,
		"title": "HAGGLE: %s" % String(entry["display_name"]).to_upper(),
		"stock_id": stock_id,
		"actor_id": exploration_state.protagonist_id if exploration_state != null else "PROTAGONIST",
		"trigger_category": D20Resolver.TRIGGER_SHOP_HAGGLE,
		"target_dc": base_dc,
		"modifiers": mods,
		"push_options": [] as Array[Dictionary],
		"costly_cost_type": INTEL_HAGGLE_CAMP_LEAK,
		"costly_cost_value": 1,
	}


func apply_haggle_result(
	stock_id: String,
	roll_result: Dictionary,
	exploration_state: ExplorationState,
	event_logger: EventLogger = null
) -> Dictionary:
	if haggle_used_this_visit:
		return {"ok": false, "reason": "HAGGLE_ALREADY_USED_THIS_VISIT"}
	haggle_used_this_visit = true

	var rules: Dictionary = shop_config.get("haggle_rules", {})
	var clean_disc := int(rules.get("clean_success_discount_salvage", 1))
	var outcome := String(roll_result.get("outcome", D20Resolver.OUTCOME_HARD_FAIL))

	var discount_granted := 0
	var leaked_camp_detail := false
	var locked_item := false

	match outcome:
		D20Resolver.OUTCOME_CRITICAL_SUCCESS:
			discount_granted = clean_disc + 1
			haggle_discounts[stock_id] = discount_granted
		D20Resolver.OUTCOME_CLEAN_SUCCESS:
			discount_granted = clean_disc
			haggle_discounts[stock_id] = discount_granted
		D20Resolver.OUTCOME_COSTLY_SUCCESS:
			discount_granted = clean_disc
			haggle_discounts[stock_id] = discount_granted
			leaked_camp_detail = true
			_record_intel_leak(INTEL_HAGGLE_CAMP_LEAK, exploration_state, event_logger, {"haggled_stock_id": stock_id})
		_:
			locked_item = true
			if not locked_item_ids.has(stock_id):
				locked_item_ids.append(stock_id)

	return {
		"ok": true,
		"stock_id": stock_id,
		"outcome": outcome,
		"discount_granted": discount_granted,
		"leaked_camp_detail": leaked_camp_detail,
		"locked_item": locked_item,
		"haggle_used_this_visit": haggle_used_this_visit,
	}


func haggle_item(
	stock_id: String,
	exploration_state: ExplorationState,
	resolver: D20Resolver,
	forced_roll: int = -1,
	event_logger: EventLogger = null
) -> Dictionary:
	var req := build_haggle_request(stock_id, exploration_state)
	if not bool(req.get("ok", false)):
		return req
	var roll_res := resolver.resolve(req, forced_roll, event_logger)
	var applied := apply_haggle_result(stock_id, roll_res, exploration_state, event_logger)
	applied["roll_result"] = roll_res
	return applied


func get_district_wagers() -> Array[Dictionary]:
	var wagers: Array[Dictionary] = []
	for w in shop_config.get("district_wagers", []):
		if typeof(w) == TYPE_DICTIONARY:
			wagers.append(w.duplicate(true))
	return wagers


func accept_wager(wager_id: String, event_logger: EventLogger = null) -> Dictionary:
	if not active_wager.is_empty() and String(active_wager.get("status", "")) == WAGER_STATUS_ACTIVE:
		return {"ok": false, "reason": "WAGER_ALREADY_ACTIVE"}
	var found: Dictionary = {}
	for w in shop_config.get("district_wagers", []):
		if typeof(w) == TYPE_DICTIONARY and String(w.get("wager_id", "")) == wager_id:
			found = w.duplicate(true)
			break
	if found.is_empty():
		return {"ok": false, "reason": "UNKNOWN_WAGER_ID"}

	active_wager = found
	active_wager["status"] = WAGER_STATUS_ACTIVE
	if event_logger != null:
		event_logger.record("DISTRICT_WAGER_ACCEPTED", "PROTAGONIST", {"wager_id": wager_id, "district_id": String(found.get("district_id", ""))})
	return {"ok": true, "active_wager": active_wager.duplicate(true)}


func evaluate_active_wager(
	event_logger: EventLogger,
	exploration_state: ExplorationState = null,
	district_override: String = ""
) -> Dictionary:
	if active_wager.is_empty() or String(active_wager.get("status", "")) != WAGER_STATUS_ACTIVE:
		return {"ok": false, "reason": "NO_ACTIVE_WAGER"}

	var wager_id := String(active_wager.get("wager_id", ""))
	var dist_id := district_override if not district_override.is_empty() else String(active_wager.get("district_id", ""))
	var won := event_logger.verify_wager_condition(wager_id, dist_id) if event_logger != null else false

	var unlocked_reward_item_id := ""
	var bonus_discount := 0
	var surrendered_consumable := ""
	var doubt_spiked := 0
	var nerve_spiked := 0

	if won:
		active_wager["status"] = WAGER_STATUS_WON
		var reward: Dictionary = active_wager.get("reward", {})
		unlocked_reward_item_id = String(reward.get("item_id", ""))
		bonus_discount = int(reward.get("bonus_discount_next_visit", 0))
		visit_bonus_discount += bonus_discount

		if not unlocked_reward_item_id.is_empty():
			var item_def := game_data.get_item(unlocked_reward_item_id) if game_data != null else {}
			if not wager_reward_stock_ids.has(unlocked_reward_item_id):
				wager_reward_stock_ids.append(unlocked_reward_item_id)
			_catalog[unlocked_reward_item_id] = {
				"stock_id": unlocked_reward_item_id,
				"kind": "ITEM",
				"item_id": unlocked_reward_item_id,
				"display_name": String(item_def.get("display_name", unlocked_reward_item_id)),
				"description": String(item_def.get("effect", "")),
				"base_cost": 0,
				"tier_number": current_tier,
				"is_fallout": false,
				"is_wager_reward": true,
				"order_idx": 50 + wager_reward_stock_ids.size(),
			}
			_remaining_stock[unlocked_reward_item_id] = int(_remaining_stock.get(unlocked_reward_item_id, 0)) + 1
	else:
		active_wager["status"] = WAGER_STATUS_LOST
		var forfeit: Dictionary = active_wager.get("forfeit", {})
		if exploration_state != null:
			var lose_count := int(forfeit.get("lose_random_consumable", 0))
			if lose_count > 0:
				var inv_keys: Array[String] = []
				for k in exploration_state.inventory.keys():
					if int(exploration_state.inventory[k]) > 0:
						inv_keys.append(String(k))
				inv_keys.sort() # Deterministic surrender order for headless tests
				if not inv_keys.is_empty():
					surrendered_consumable = inv_keys[0]
					exploration_state.consume_item(surrendered_consumable, 1)

			doubt_spiked = int(forfeit.get("party_doubt_delta", 0))
			if doubt_spiked > 0:
				var comp_ids: Array[String] = []
				for uid in exploration_state.party_order:
					if uid != exploration_state.protagonist_id:
						comp_ids.append(uid)
				exploration_state.psychology.apply_doubt_spike(comp_ids, doubt_spiked, "WAGER_FORFEIT", event_logger)
				exploration_state.psychology.sync_all_to_units(exploration_state.party_units)

			nerve_spiked = int(forfeit.get("party_nerve_delta", 0))
			if nerve_spiked > 0:
				exploration_state.psychology.on_acute_threat(exploration_state.party_order, nerve_spiked, false, event_logger)
				exploration_state.psychology.sync_all_to_units(exploration_state.party_units)

	var result := {
		"ok": true,
		"wager_id": wager_id,
		"district_id": dist_id,
		"status": String(active_wager["status"]),
		"won": won,
		"unlocked_reward_item_id": unlocked_reward_item_id,
		"bonus_discount_next_visit": bonus_discount,
		"surrendered_consumable": surrendered_consumable,
		"party_doubt_delta": doubt_spiked,
		"party_nerve_delta": nerve_spiked,
	}
	if event_logger != null:
		event_logger.record("DISTRICT_WAGER_RESOLVED", "PROTAGONIST", result)
	return result


func escalate_tier() -> Dictionary:
	var prev_tier := current_tier
	if current_tier < 3:
		current_tier += 1
	var cleared_locks := locked_item_ids.duplicate()
	locked_item_ids.clear()
	_init_tier_stock(current_tier)
	return {
		"previous_tier": prev_tier,
		"current_tier": current_tier,
		"cleared_locked_item_ids": cleared_locks,
	}


func on_avatar_defeated() -> Dictionary:
	avatars_defeated += 1
	var milestone := avatars_defeated + anchors_touched
	var target_tier := 2 if milestone == 1 else (3 if milestone >= 2 else 1)
	if target_tier > current_tier:
		return escalate_tier()
	return {"previous_tier": current_tier, "current_tier": current_tier, "cleared_locked_item_ids": [] as Array[String]}


func on_anchor_touched() -> Dictionary:
	anchors_touched += 1
	var milestone := avatars_defeated + anchors_touched
	var target_tier := 2 if milestone == 1 else (3 if milestone >= 2 else 1)
	if target_tier > current_tier:
		return escalate_tier()
	return {"previous_tier": current_tier, "current_tier": current_tier, "cleared_locked_item_ids": [] as Array[String]}


func resolve_district_milestone(
	milestone_type: String,
	district_id: String,
	event_logger: EventLogger,
	exploration_state: ExplorationState = null,
	fallen_unrecruited_leads: Array[String] = []
) -> Dictionary:
	var wager_res: Dictionary = {}
	if not active_wager.is_empty() and String(active_wager.get("status", "")) == WAGER_STATUS_ACTIVE:
		if String(active_wager.get("district_id", "")) == district_id or district_id.is_empty():
			wager_res = evaluate_active_wager(event_logger, exploration_state, district_id)

	var tier_res: Dictionary = {}
	if milestone_type == "ANCHOR_TOUCHED":
		tier_res = on_anchor_touched()
	else:
		tier_res = on_avatar_defeated()

	var fallout_injected: Array[Dictionary] = []
	for lead_id in fallen_unrecruited_leads:
		var fo := inject_fallen_lead_fallout(lead_id)
		if bool(fo.get("ok", false)):
			fallout_injected.append(fo)

	return {
		"milestone_type": milestone_type,
		"district_id": district_id,
		"wager_result": wager_res,
		"tier_escalation": tier_res,
		"fallout_injected": fallout_injected,
	}


func inject_fallen_lead_fallout(lead_id: String) -> Dictionary:
	var fallout_table: Dictionary = shop_config.get("fallen_lead_fallout_stock", {})
	if not fallout_table.has(lead_id):
		return {"ok": false, "reason": "UNKNOWN_FALLEN_LEAD"}
	if fallout_stock_ids.has(lead_id):
		return {"ok": false, "reason": "ALREADY_INJECTED"}

	var spec: Dictionary = fallout_table[lead_id]
	var iid := String(spec.get("item_id", ""))
	var cost := int(spec.get("salvage_cost", 3))
	fallout_stock_ids.append(lead_id)

	var item_def := game_data.get_item(iid) if game_data != null else {}
	_catalog[iid] = {
		"stock_id": iid,
		"kind": "ITEM",
		"item_id": iid,
		"display_name": String(item_def.get("display_name", iid)),
		"description": String(item_def.get("effect", "")),
		"base_cost": cost,
		"tier_number": current_tier,
		"is_fallout": true,
		"fallen_lead_id": lead_id,
		"order_idx": 900 + fallout_stock_ids.size(),
	}
	_remaining_stock[iid] = int(_remaining_stock.get(iid, 0)) + 1
	return {"ok": true, "lead_id": lead_id, "item_id": iid, "salvage_cost": cost}


func to_schema_dict() -> Dictionary:
	return {
		"current_tier": current_tier,
		"avatars_defeated": avatars_defeated,
		"anchors_touched": anchors_touched,
		"haggle_used_this_visit": haggle_used_this_visit,
		"locked_item_ids": locked_item_ids.duplicate(),
		"fallout_stock_ids": fallout_stock_ids.duplicate(),
		"wager_reward_stock_ids": wager_reward_stock_ids.duplicate(),
		"sold_intel_flags": sold_intel_flags.duplicate(),
		"active_wager": active_wager.duplicate(true),
	}


func _init_tier_stock(tier_number: int) -> void:
	var tiers: Array = shop_config.get("tiers", [])
	var idx := tier_number - 1
	if idx < 0 or idx >= tiers.size():
		return
	var tier_data: Dictionary = tiers[idx]
	var order := 0
	for raw in tier_data.get("stock", []):
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		order += 1
		var cost := int(raw.get("salvage_cost", 1))
		var qty := int(raw.get("quantity", 1))
		var entry: Dictionary = {
			"tier_number": tier_number,
			"base_cost": cost,
			"is_fallout": false,
			"order_idx": order,
		}
		var sid := ""
		if raw.has("item_id"):
			var iid := String(raw["item_id"])
			var item_def := game_data.get_item(iid) if game_data != null else {}
			sid = iid
			entry["kind"] = "ITEM"
			entry["item_id"] = iid
			entry["display_name"] = String(item_def.get("display_name", iid))
			entry["description"] = String(item_def.get("effect", ""))
		elif raw.has("deck_unlock_id"):
			var did := String(raw["deck_unlock_id"])
			var deck_def := game_data.get_dialect_deck(did) if game_data != null else {}
			sid = did
			entry["kind"] = "DECK"
			entry["deck_unlock_id"] = did
			entry["display_name"] = String(deck_def.get("display_name", did))
			var bonus_val: Variant = deck_def.get("mechanical_bonus", {})
			if typeof(bonus_val) == TYPE_DICTIONARY:
				entry["description"] = String(bonus_val.get("description", deck_def.get("theme", "")))
			else:
				entry["description"] = String(bonus_val)
		elif raw.has("passphrase_slip_refill"):
			sid = "PASSPHRASE_SLIP_REFILL_T%d" % tier_number
			entry["kind"] = "PASSPHRASE_REFILL"
			entry["passphrase_slip_refill"] = int(raw["passphrase_slip_refill"])
			entry["display_name"] = String(raw.get("display_name", sid))
			entry["description"] = String(raw.get("description", ""))
		elif raw.has("mortal_name_dossier"):
			sid = "MORTAL_NAME_DOSSIER_T%d" % tier_number
			entry["kind"] = "MORTAL_NAME_DOSSIER"
			entry["mortal_name_dossier"] = String(raw["mortal_name_dossier"])
			entry["display_name"] = String(raw.get("display_name", sid))
			entry["description"] = String(raw.get("description", ""))

		if not sid.is_empty():
			entry["stock_id"] = sid
			_catalog[sid] = entry
			if not _remaining_stock.has(sid):
				_remaining_stock[sid] = qty


func _get_intel_discount_value(intel_type: String) -> int:
	for raw in shop_config.get("intel_trade_discounts", []):
		if typeof(raw) == TYPE_DICTIONARY and String(raw.get("intel_type", "")) == intel_type:
			return int(raw.get("discount_salvage", 0))
	return 0


func _resolve_item_uses(item_id: String) -> int:
	if game_data == null:
		return 1
	var item_def := game_data.get_item(item_id)
	var raw_uses: Variant = item_def.get("uses", 1)
	if typeof(raw_uses) == TYPE_STRING and String(raw_uses) == "REUSABLE":
		return -1
	return int(raw_uses)


func _record_intel_leak(
	intel_type: String,
	exploration_state: ExplorationState,
	event_logger: EventLogger,
	extra: Dictionary = {}
) -> void:
	if not sold_intel_flags.has(intel_type):
		sold_intel_flags.append(intel_type)
	if exploration_state != null:
		exploration_state.record_rumor_intel(intel_type, vendor_id, extra)
	if event_logger != null:
		event_logger.record_sold_intel(intel_type, vendor_id, extra)
