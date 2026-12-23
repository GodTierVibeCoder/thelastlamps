class_name SaveManager
extends RefCounted
## Pure headless JSON Save/Load serializer for The Last Lamps vertical slice runs.
## Persists CampaignState, ExplorationState, party HP/traits, hidden Nerve/Doubt & Binding Promises,
## 6-Slot Codebook ink/fog/passphrases, SpeculatorShop stock/locks/wager, finite patrols & scavenged caches.
## Zero Node/UI imports and zero hardcoded narrative prose.

const SAVE_SCHEMA_VERSION := "1.0.0"
const DEFAULT_SAVE_PATH := "user://save_slot_1.json"


static func has_save(path: String = DEFAULT_SAVE_PATH) -> bool:
	return FileAccess.file_exists(path)


static func delete_save(path: String = DEFAULT_SAVE_PATH) -> bool:
	if not FileAccess.file_exists(path):
		return false
	return DirAccess.remove_absolute(ProjectSettings.globalize_path(path)) == OK


static func get_save_summary(path: String = DEFAULT_SAVE_PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var raw := _read_json_file(path)
	if not bool(raw.get("ok", false)):
		return {}
	var data: Dictionary = raw["data"]
	var summary: Dictionary = data.get("summary", {})
	return summary.duplicate(true)


static func save_to_file(
	path: String,
	campaign: CampaignState,
	exp_state: ExplorationState,
	codebook: CodebookLedger,
	shop: SpeculatorShop
) -> Dictionary:
	if campaign == null or exp_state == null:
		return {"ok": false, "reason": "MISSING_STATE"}
	var target_path := path if not path.is_empty() else DEFAULT_SAVE_PATH
	var payload := serialize_run(campaign, exp_state, codebook, shop)
	var json_text := JSON.stringify(payload, "  ")
	var file := FileAccess.open(target_path, FileAccess.WRITE)
	if file == null:
		return {"ok": false, "reason": "FILE_OPEN_WRITE_FAILED", "path": target_path}
	file.store_string(json_text)
	file.close()
	return {"ok": true, "path": target_path, "summary": payload["summary"].duplicate(true)}


static func load_from_file(
	path: String,
	game_data: GameData,
	ldtk_map: LdtkMap = null,
	event_logger: EventLogger = null
) -> Dictionary:
	var target_path := path if not path.is_empty() else DEFAULT_SAVE_PATH
	var raw := _read_json_file(target_path)
	if not bool(raw.get("ok", false)):
		return raw
	return deserialize_run(raw["data"], game_data, ldtk_map, event_logger)


static func serialize_run(
	campaign: CampaignState,
	exp_state: ExplorationState,
	codebook: CodebookLedger,
	shop: SpeculatorShop
) -> Dictionary:
	var active_cb := codebook if codebook != null else campaign.codebook
	var active_shop := shop if shop != null else campaign.shop

	# Sync latest Exploration values into snapshot so Campaign & Exploration remain consistent.
	var party_units_dict: Dictionary = {}
	for uid in exp_state.party_order:
		var u := exp_state.get_party_unit(uid)
		if u == null:
			continue
		party_units_dict[uid] = {
			"unit_id": u.unit_id,
			"template_id": u.template_id,
			"is_protagonist": u.is_protagonist,
			"lane": u.lane,
			"hp": u.hp,
			"max_hp": u.max_hp,
			"stagger_damage": u.stagger_damage,
			"is_staggered": u.is_staggered,
			"is_alive": u.is_alive,
			"is_blind": u.is_blind,
			"is_deaf": u.is_deaf,
			"base_gaze_locks": u.base_gaze_locks,
			"active_nerve_states": u.active_nerve_states.duplicate(),
			"active_doubt_states": u.active_doubt_states.duplicate(),
			"silent_ai_profile": u.silent_ai_profile.duplicate(true),
		}

	var psych_dict: Dictionary = {}
	var psych_eng := exp_state.psychology if exp_state.psychology != null else campaign.psychology
	if psych_eng != null:
		for uid_v in psych_eng.profiles.keys():
			var uid := String(uid_v)
			var p: CompanionPsychology = psych_eng.profiles[uid]
			var prof_d := p.to_schema_dict()
			prof_d["primary_nerve_state"] = p.primary_nerve_state
			prof_d["immune_to_doubt"] = p.immune_to_doubt
			psych_dict[uid] = prof_d

	var patrols_ser: Array[Dictionary] = []
	for p in exp_state.patrols:
		var pc: Vector2i = p.get("cell", Vector2i.ZERO)
		patrols_ser.append({
			"patrol_id": String(p.get("patrol_id", "")),
			"room_id": String(p.get("room_id", "")),
			"cell": [pc.x, pc.y],
			"archetype": String(p.get("archetype", CombatUnit.ARCHETYPE_SIGHT_SENSITIVE)),
			"enemy_id": String(p.get("enemy_id", "SLIP_STALKER")),
			"patrol_ticks": int(p.get("patrol_ticks", 0)),
			"alerted": bool(p.get("alerted", false)),
			"alert_source": String(p.get("alert_source", "")),
		})

	var crumbs_ser: Array[Dictionary] = []
	for c in exp_state.breadcrumbs:
		var cc: Vector2i = c.get("cell", Vector2i.ZERO)
		var cd: Vector2i = c.get("direction", Vector2i(1, 0))
		crumbs_ser.append({
			"id": String(c.get("id", "")),
			"room_id": String(c.get("room_id", "")),
			"cell": [cc.x, cc.y],
			"item_id": String(c.get("item_id", "")),
			"direction": [cd.x, cd.y],
			"forged": bool(c.get("forged", false)),
			"anomaly_code": String(c.get("anomaly_code", "")),
			"erased": bool(c.get("erased", false)),
			"verified_safe": bool(c.get("verified_safe", false)),
		})

	var codebook_ser: Dictionary = {}
	if active_cb != null:
		var slots_ser: Dictionary = {}
		for slot_id in CodebookLedger.TACTICAL_SLOTS:
			slots_ser[slot_id] = active_cb.get_slot(slot_id)
		codebook_ser = {
			"active_dialect_deck_id": active_cb.active_dialect_deck_id,
			"slots": slots_ser,
			"bluff_key": active_cb.bluff_key.duplicate(true),
			"passphrase_strip": active_cb.passphrase_strip.duplicate(true),
		}

	var shop_ser: Dictionary = {}
	if active_shop != null:
		shop_ser = active_shop.to_schema_dict()
		shop_ser["visit_bonus_discount"] = active_shop.visit_bonus_discount
		shop_ser["haggle_discounts"] = active_shop.haggle_discounts.duplicate(true)
		shop_ser["remaining_stock"] = active_shop._remaining_stock.duplicate(true)

	var summary := {
		"lead_id": campaign.lead_id,
		"district_id": exp_state.district_id,
		"room_id": exp_state.current_room_id,
		"salvage_count": exp_state.salvage_count,
		"anchor_weight": campaign.get_anchor_weight(),
		"defeated_avatar_count": campaign.defeated_avatar_ids.size(),
		"remaining_patrols": exp_state.patrols.size(),
		"party_size": exp_state.party_order.size(),
	}

	return {
		"schema_version": SAVE_SCHEMA_VERSION,
		"saved_at_unix": int(Time.get_unix_time_from_system()),
		"summary": summary,
		"campaign": {
			"lead_id": campaign.lead_id,
			"current_district_id": exp_state.district_id,
			"visited_district_ids": campaign.visited_district_ids.duplicate(),
			"party_order": exp_state.party_order.duplicate(),
			"reserve_companion_ids": campaign.reserve_companion_ids.duplicate(),
			"recruited_side_companion_ids": campaign.recruited_side_companion_ids.duplicate(),
			"fallen_unrecruited_lead_ids": campaign.fallen_unrecruited_lead_ids.duplicate(),
			"completed_npc_encounter_ids": campaign.completed_npc_encounter_ids.duplicate(),
			"salvage_count": exp_state.salvage_count,
			"room_exposure": exp_state.room_exposure,
			"inventory": exp_state.inventory.duplicate(true),
			"unlocked_deck_ids": exp_state.unlocked_decks.duplicate(),
			"known_mortal_names": campaign.known_mortal_names.duplicate(),
			"defeated_avatar_ids": campaign.defeated_avatar_ids.duplicate(),
			"claimed_anchor_ids": campaign.claimed_anchor_ids.duplicate(),
			"shattered_anchor_ids": campaign.shattered_anchor_ids.duplicate(),
			"natural_anchor_weight": campaign.natural_anchor_weight,
			"floor_knowledge": exp_state.floor_knowledge.duplicate(true),
			"sold_intel_flags": campaign.sold_intel_flags.duplicate(),
		},
		"party_units": party_units_dict,
		"psychology": psych_dict,
		"codebook": codebook_ser,
		"exploration": {
			"district_id": exp_state.district_id,
			"current_room_id": exp_state.current_room_id,
			"party_cell": [exp_state.party_cell.x, exp_state.party_cell.y],
			"facing": [exp_state.facing.x, exp_state.facing.y],
			"pace": exp_state.pace,
			"step_count": exp_state.step_count,
			"marching_watch": exp_state.marching_watch.duplicate(true),
			"salvage_count": exp_state.salvage_count,
			"inventory": exp_state.inventory.duplicate(true),
			"unlocked_decks": exp_state.unlocked_decks.duplicate(),
			"passphrase_bonus_slips": exp_state.passphrase_bonus_slips,
			"known_mortal_names": exp_state.known_mortal_names.duplicate(),
			"room_exposure": exp_state.room_exposure,
			"lantern_lit": exp_state.lantern_lit,
			"patrols_paused_in_alcove": exp_state.patrols_paused_in_alcove,
			"patrols_initialized": true,
			"patrols": patrols_ser,
			"scavenged_nodes": exp_state.scavenged_nodes.duplicate(true),
			"scouted_doors": exp_state.scouted_doors.duplicate(true),
			"breadcrumbs": crumbs_ser,
			"hand_drawn_map": exp_state.hand_drawn_map.duplicate(true),
			"pending_combat_setup": exp_state.pending_combat_setup.duplicate(true),
			"floor_knowledge": exp_state.floor_knowledge.duplicate(true),
		},
		"shop": shop_ser,
	}


static func deserialize_run(
	payload: Dictionary,
	game_data: GameData,
	ldtk_map: LdtkMap = null,
	event_logger: EventLogger = null
) -> Dictionary:
	if game_data == null:
		return {"ok": false, "reason": "MISSING_GAME_DATA"}
	if not payload.has("campaign") or not payload.has("exploration"):
		return {"ok": false, "reason": "INVALID_SAVE_PAYLOAD"}

	var logger := event_logger if event_logger != null else EventLogger.new()
	var c_data: Dictionary = payload["campaign"]
	var e_data: Dictionary = payload["exploration"]
	var u_map: Dictionary = payload.get("party_units", {})
	var p_map: Dictionary = payload.get("psychology", {})
	var cb_data: Dictionary = payload.get("codebook", {})
	var sh_data: Dictionary = payload.get("shop", {})

	var campaign := CampaignState.new(game_data, logger)
	campaign.lead_id = String(c_data.get("lead_id", "TESSA"))
	campaign.current_district_id = String(c_data.get("current_district_id", "ZONE_0_DRY_SLUICES"))
	campaign.visited_district_ids = _to_string_array(c_data.get("visited_district_ids", [campaign.current_district_id]))
	campaign.opening_data = game_data.get_opening(campaign.lead_id)
	campaign.reserve_companion_ids = _to_string_array(c_data.get("reserve_companion_ids", []))
	campaign.recruited_side_companion_ids = _to_string_array(c_data.get("recruited_side_companion_ids", []))
	campaign.fallen_unrecruited_lead_ids = _to_string_array(c_data.get("fallen_unrecruited_lead_ids", []))
	campaign.completed_npc_encounter_ids = _to_string_array(c_data.get("completed_npc_encounter_ids", []))
	campaign.salvage_count = int(c_data.get("salvage_count", 2))
	campaign.room_exposure = int(c_data.get("room_exposure", 0))
	campaign.inventory = _to_int_dict(c_data.get("inventory", {}))
	campaign.unlocked_deck_ids = _to_string_array(c_data.get("unlocked_deck_ids", []))
	campaign.known_mortal_names = _to_string_array(c_data.get("known_mortal_names", []))
	campaign.defeated_avatar_ids = _to_string_array(c_data.get("defeated_avatar_ids", []))
	campaign.claimed_anchor_ids = _to_string_array(c_data.get("claimed_anchor_ids", []))
	campaign.shattered_anchor_ids = _to_string_array(c_data.get("shattered_anchor_ids", []))
	campaign.natural_anchor_weight = int(c_data.get("natural_anchor_weight", 0))
	campaign.sold_intel_flags = _to_string_array(c_data.get("sold_intel_flags", []))
	campaign.floor_knowledge = _normalize_floor_knowledge(c_data.get("floor_knowledge", {}))

	# Rehydrate Party Units & PsychologyEngine
	var psych := PsychologyEngine.new()
	campaign.psychology = psych
	campaign.party_order.clear()
	campaign.party_units.clear()

	var saved_order := _to_string_array(c_data.get("party_order", []))
	for uid in saved_order:
		var u_rec: Dictionary = u_map.get(uid, {})
		var tpl_id := String(u_rec.get("template_id", uid))
		var prof := game_data.get_companion(tpl_id)
		if prof.is_empty():
			prof = game_data.get_companion(uid)
		var is_protag := bool(u_rec.get("is_protagonist", uid == campaign.lead_id))
		var lane := String(u_rec.get("lane", CombatUnit.LANE_FRONT))
		var unit := CombatUnit.create_party_member(uid, prof, is_protag, lane)
		unit.max_hp = int(u_rec.get("max_hp", unit.max_hp))
		unit.hp = clampi(int(u_rec.get("hp", unit.max_hp)), 0, unit.max_hp)
		unit.stagger_damage = int(u_rec.get("stagger_damage", 0))
		unit.is_staggered = bool(u_rec.get("is_staggered", false))
		unit.is_alive = bool(u_rec.get("is_alive", unit.hp > 0))
		unit.is_blind = bool(u_rec.get("is_blind", unit.is_blind))
		unit.is_deaf = bool(u_rec.get("is_deaf", unit.is_deaf))
		unit.base_gaze_locks = int(u_rec.get("base_gaze_locks", unit.base_gaze_locks))
		unit.active_nerve_states = _to_string_array(u_rec.get("active_nerve_states", []))
		unit.active_doubt_states = _to_string_array(u_rec.get("active_doubt_states", []))
		if typeof(u_rec.get("silent_ai_profile", null)) == TYPE_DICTIONARY and not u_rec["silent_ai_profile"].is_empty():
			unit.silent_ai_profile = u_rec["silent_ai_profile"].duplicate(true)

		campaign.party_units[uid] = unit
		campaign.party_order.append(uid)
		var cp := psych.register_unit(unit)
		if cp != null and p_map.has(uid):
			var pr: Dictionary = p_map[uid]
			cp.nerve_hidden = clampi(int(pr.get("nerve_hidden", cp.nerve_hidden)), 0, 100)
			cp.doubt_hidden = clampi(int(pr.get("doubt_hidden", cp.doubt_hidden)), 0, 100)
			cp.primary_nerve_state = String(pr.get("primary_nerve_state", cp.primary_nerve_state))
			cp.immune_to_doubt = bool(pr.get("immune_to_doubt", cp.immune_to_doubt))
			cp.active_nerve_states = _to_string_array(pr.get("active_nerve_states", []))
			cp.active_doubt_states = _to_string_array(pr.get("active_doubt_states", []))
			cp.binding_promises.clear()
			for bp in pr.get("binding_promises", []):
				if typeof(bp) == TYPE_DICTIONARY:
					cp.binding_promises.append({
						"rule": String(bp.get("rule", "")),
						"rooms_remaining": int(bp.get("rooms_remaining", 1)),
					})
			if typeof(pr.get("silent_ai_profile", null)) == TYPE_DICTIONARY and not pr["silent_ai_profile"].is_empty():
				cp.silent_ai_profile = pr["silent_ai_profile"].duplicate(true)
			cp.sync_to_unit(unit)

	# Rehydrate CodebookLedger
	var deck_id := String(cb_data.get("active_dialect_deck_id", "BENCH_MARK_CANT"))
	var deck_data := game_data.get_dialect_deck(deck_id)
	var codebook := CodebookLedger.new(deck_data, campaign.lead_id, 0)
	var saved_slots: Dictionary = cb_data.get("slots", {})
	for slot_id in CodebookLedger.TACTICAL_SLOTS:
		if saved_slots.has(slot_id) and typeof(saved_slots[slot_id]) == TYPE_DICTIONARY:
			var ss: Dictionary = saved_slots[slot_id]
			codebook.slots[slot_id] = {
				"slot_id": slot_id,
				"entry_index": int(ss.get("entry_index", 0)),
				"shout_text_id": String(ss.get("shout_text_id", "")),
				"shout_text": String(ss.get("shout_text", slot_id)),
				"sign_text": String(ss.get("sign_text", slot_id)),
				"shout_ink": String(ss.get("shout_ink", CodebookLedger.INK_BLACK)),
				"sign_ink": String(ss.get("sign_ink", CodebookLedger.INK_BLACK)),
				"sign_width": String(ss.get("sign_width", CodebookLedger.WIDTH_TIGHT)),
				"author_id": String(ss.get("author_id", campaign.lead_id)),
				"fog_unit_ids": _to_string_array(ss.get("fog_unit_ids", [])),
				"shout_exposures": int(ss.get("shout_exposures", 0)),
				"sign_exposures": int(ss.get("sign_exposures", 0)),
			}
	var saved_bluff: Dictionary = cb_data.get("bluff_key", {})
	if not saved_bluff.is_empty():
		codebook.bluff_key = {
			"slot_id": CodebookLedger.SLOT_BLUFF_KEY,
			"sign_text_id": String(saved_bluff.get("sign_text_id", "")),
			"sign_text": String(saved_bluff.get("sign_text", CodebookLedger.SLOT_BLUFF_KEY)),
			"sign_ink": String(saved_bluff.get("sign_ink", CodebookLedger.INK_BLACK)),
			"sign_width": String(saved_bluff.get("sign_width", CodebookLedger.WIDTH_TIGHT)),
			"fog_unit_ids": _to_string_array(saved_bluff.get("fog_unit_ids", [])),
			"sign_exposures": int(saved_bluff.get("sign_exposures", 0)),
		}
	codebook.passphrase_strip.clear()
	for slip in cb_data.get("passphrase_strip", []):
		if typeof(slip) == TYPE_DICTIONARY:
			var sc: Dictionary = {
				"id": String(slip.get("id", "PASS")),
				"source_event_id": String(slip.get("source_event_id", "RESTORED")),
				"used": bool(slip.get("used", false)),
				"compromised": bool(slip.get("compromised", false)),
			}
			if slip.has("used_by"):
				sc["used_by"] = String(slip["used_by"])
			codebook.passphrase_strip.append(sc)
	campaign.codebook = codebook

	# Rehydrate SpeculatorShop
	var shop := SpeculatorShop.new(game_data)
	var saved_tier := clampi(int(sh_data.get("current_tier", 1)), 1, 3)
	for t in range(1, saved_tier + 1):
		shop._init_tier_stock(t)
	shop.current_tier = saved_tier
	shop.avatars_defeated = int(sh_data.get("avatars_defeated", 0))
	shop.anchors_touched = int(sh_data.get("anchors_touched", 0))
	shop.haggle_used_this_visit = bool(sh_data.get("haggle_used_this_visit", false))
	shop.visit_bonus_discount = int(sh_data.get("visit_bonus_discount", 0))
	shop.locked_item_ids = _to_string_array(sh_data.get("locked_item_ids", []))
	shop.haggle_discounts = _to_int_dict(sh_data.get("haggle_discounts", {}))
	shop.sold_intel_flags = _to_string_array(sh_data.get("sold_intel_flags", []))
	shop.active_wager = sh_data.get("active_wager", {}).duplicate(true)
	for fallen_id in _to_string_array(sh_data.get("fallout_stock_ids", [])):
		shop.inject_fallen_lead_fallout(fallen_id)
	for reward_iid in _to_string_array(sh_data.get("wager_reward_stock_ids", [])):
		var item_def := game_data.get_item(reward_iid)
		shop.wager_reward_stock_ids.append(reward_iid)
		shop._catalog[reward_iid] = {
			"stock_id": reward_iid,
			"kind": "ITEM",
			"item_id": reward_iid,
			"display_name": String(item_def.get("display_name", reward_iid)),
			"description": String(item_def.get("effect", "")),
			"base_cost": 0,
			"tier_number": shop.current_tier,
			"is_fallout": false,
			"is_wager_reward": true,
			"order_idx": 50 + shop.wager_reward_stock_ids.size(),
		}
	var rem_stock := _to_int_dict(sh_data.get("remaining_stock", {}))
	for sk in rem_stock.keys():
		shop._remaining_stock[sk] = rem_stock[sk]
	campaign.shop = shop

	# Rehydrate ExplorationState (sharing party_units & psychology with CampaignState)
	var exp_state := ExplorationState.new()
	exp_state.district_id = String(e_data.get("district_id", campaign.current_district_id))
	exp_state.current_room_id = String(e_data.get("current_room_id", "ROOM_01_NORTH_GATE"))
	if ldtk_map != null and ldtk_map.is_loaded and not ldtk_map.has_room(exp_state.current_room_id):
		var rids := ldtk_map.get_room_ids()
		if not rids.is_empty():
			exp_state.current_room_id = rids[0]
	exp_state.party_cell = _to_vec2i(e_data.get("party_cell", [2, 1]), Vector2i(2, 1))
	exp_state.facing = _to_vec2i(e_data.get("facing", [1, 0]), Vector2i(1, 0))
	exp_state.pace = String(e_data.get("pace", ExplorationState.PACE_CREEP))
	exp_state.step_count = int(e_data.get("step_count", 0))
	var raw_watch: Dictionary = e_data.get("marching_watch", {})
	if not raw_watch.is_empty():
		exp_state.marching_watch = {
			ExplorationState.WATCH_POINT: String(raw_watch.get(ExplorationState.WATCH_POINT, campaign.lead_id)),
			ExplorationState.WATCH_REARGUARD: String(raw_watch.get(ExplorationState.WATCH_REARGUARD, "")),
			ExplorationState.WATCH_LISTENER: String(raw_watch.get(ExplorationState.WATCH_LISTENER, "")),
		}
	exp_state.party_order = campaign.party_order.duplicate()
	exp_state.party_units = campaign.party_units
	exp_state.protagonist_id = campaign.lead_id
	exp_state.psychology = psych
	exp_state.salvage_count = int(e_data.get("salvage_count", campaign.salvage_count))
	exp_state.inventory = _to_int_dict(e_data.get("inventory", campaign.inventory))
	exp_state.unlocked_decks = _to_string_array(e_data.get("unlocked_decks", campaign.unlocked_deck_ids))
	exp_state.passphrase_bonus_slips = int(e_data.get("passphrase_bonus_slips", 0))
	exp_state.known_mortal_names = _to_string_array(e_data.get("known_mortal_names", campaign.known_mortal_names))
	exp_state.room_exposure = int(e_data.get("room_exposure", campaign.room_exposure))
	exp_state.lantern_lit = bool(e_data.get("lantern_lit", true))
	exp_state.patrols_paused_in_alcove = bool(e_data.get("patrols_paused_in_alcove", false))
	exp_state.patrols_initialized = bool(e_data.get("patrols_initialized", true))

	exp_state.patrols.clear()
	for p in e_data.get("patrols", []):
		if typeof(p) != TYPE_DICTIONARY:
			continue
		exp_state.patrols.append({
			"patrol_id": String(p.get("patrol_id", "")),
			"room_id": String(p.get("room_id", "")),
			"cell": _to_vec2i(p.get("cell", [0, 0]), Vector2i.ZERO),
			"archetype": String(p.get("archetype", CombatUnit.ARCHETYPE_SIGHT_SENSITIVE)),
			"enemy_id": String(p.get("enemy_id", "SLIP_STALKER")),
			"patrol_ticks": int(p.get("patrol_ticks", 0)),
			"alerted": bool(p.get("alerted", false)),
			"alert_source": String(p.get("alert_source", "")),
		})

	exp_state.scavenged_nodes = {}
	for nk in e_data.get("scavenged_nodes", {}).keys():
		exp_state.scavenged_nodes[String(nk)] = true
	exp_state.scouted_doors = e_data.get("scouted_doors", {}).duplicate(true)

	exp_state.breadcrumbs.clear()
	for c in e_data.get("breadcrumbs", []):
		if typeof(c) != TYPE_DICTIONARY:
			continue
		exp_state.breadcrumbs.append({
			"id": String(c.get("id", "")),
			"room_id": String(c.get("room_id", "")),
			"cell": _to_vec2i(c.get("cell", [0, 0]), Vector2i.ZERO),
			"item_id": String(c.get("item_id", "")),
			"direction": _to_vec2i(c.get("direction", [1, 0]), Vector2i(1, 0)),
			"forged": bool(c.get("forged", false)),
			"anomaly_code": String(c.get("anomaly_code", "")),
			"erased": bool(c.get("erased", false)),
			"verified_safe": bool(c.get("verified_safe", false)),
		})

	exp_state.hand_drawn_map = e_data.get("hand_drawn_map", {}).duplicate(true)
	exp_state.pending_combat_setup = e_data.get("pending_combat_setup", {}).duplicate(true)
	exp_state.floor_knowledge = _normalize_floor_knowledge(e_data.get("floor_knowledge", campaign.floor_knowledge))

	logger.set_context(exp_state.district_id, exp_state.current_room_id, exp_state.step_count)
	return {
		"ok": true,
		"campaign": campaign,
		"exploration_state": exp_state,
		"codebook": codebook,
		"shop": shop,
		"summary": payload.get("summary", {}).duplicate(true),
	}


static func _read_json_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "reason": "SAVE_NOT_FOUND", "path": path}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {"ok": false, "reason": "FILE_OPEN_READ_FAILED", "path": path}
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"ok": false, "reason": "CORRUPT_SAVE_JSON", "path": path}
	return {"ok": true, "data": parsed}


static func _to_string_array(raw: Variant) -> Array[String]:
	var out: Array[String] = []
	if typeof(raw) == TYPE_ARRAY:
		for item in raw:
			out.append(String(item))
	return out


static func _to_int_dict(raw: Variant) -> Dictionary:
	var out: Dictionary = {}
	if typeof(raw) == TYPE_DICTIONARY:
		for k in raw.keys():
			out[String(k)] = int(raw[k])
	return out


static func _to_vec2i(raw: Variant, fallback: Vector2i) -> Vector2i:
	if typeof(raw) == TYPE_VECTOR2I:
		return raw
	if typeof(raw) == TYPE_ARRAY and raw.size() >= 2:
		return Vector2i(int(raw[0]), int(raw[1]))
	return fallback


static func _normalize_floor_knowledge(raw: Variant) -> Dictionary:
	var src: Dictionary = raw if typeof(raw) == TYPE_DICTIONARY else {}
	var voice_samples: Dictionary = {}
	var raw_vs: Variant = src.get("mimic_voice_samples", {})
	if typeof(raw_vs) == TYPE_DICTIONARY:
		for k in raw_vs.keys():
			voice_samples[String(k)] = int(raw_vs[k])
	var rumors: Array[Dictionary] = []
	var raw_rumors: Variant = src.get("rumor_graph", [])
	if typeof(raw_rumors) == TYPE_ARRAY:
		for r in raw_rumors:
			if typeof(r) == TYPE_DICTIONARY:
				rumors.append(r.duplicate(true))
	return {
		"burned_shouts": _to_string_array(src.get("burned_shouts", [])),
		"clocked_shouts": _to_string_array(src.get("clocked_shouts", [])),
		"burned_signs": _to_string_array(src.get("burned_signs", [])),
		"mimic_voice_samples": voice_samples,
		"leaked_names": _to_string_array(src.get("leaked_names", [])),
		"sold_intel_flags": _to_string_array(src.get("sold_intel_flags", [])),
		"rumor_graph": rumors,
	}
