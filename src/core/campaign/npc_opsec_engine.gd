class_name NpcOpsecEngine
extends RefCounted
## Pure headless NPC OpSec branching encounter resolver (Phase 6).
## Loaded strictly from /data/npc_encounters.json via GameData.
## Enforces Loose-Lips leaks (writing true names/camp intel into floor_knowledge & sold_intel_flags),
## clean Street-Name deflection, side-companion recruitment, and d20 OpSec Social Checks.

var game_data: GameData
var d20_resolver: D20Resolver
var event_logger: EventLogger


func _init(
	data: GameData,
	resolver: D20Resolver = null,
	logger: EventLogger = null
) -> void:
	game_data = data
	d20_resolver = resolver if resolver != null else D20Resolver.new(606)
	event_logger = logger if logger != null else EventLogger.new()


func get_encounter(encounter_id: String) -> Dictionary:
	return game_data.get_npc_encounter(encounter_id)


func build_choice_d20_request(
	encounter_id: String,
	choice_id: String,
	campaign: CampaignState,
	selected_push_ids: Array[String] = []
) -> Dictionary:
	var choice := _find_choice(encounter_id, choice_id)
	if choice.is_empty() or not choice.has("d20_check"):
		return {}
	var cfg: Dictionary = choice["d20_check"]
	var check_tag := String(cfg.get("check_tag", "opsec_lie"))
	var target_dc := int(cfg.get("target_dc", 13))
	var mods: Array[Dictionary] = []

	# Collect party d20_modifiers from companions.json (e.g. Clara +3 opsec_lie, Veda +2 opsec_lie, Joram +2 all_risk_checks)
	if campaign != null:
		var best_tag_mod := 0
		var best_tag_source := ""
		for uid in campaign.party_order:
			var u: CombatUnit = campaign.party_units.get(uid, null)
			if u == null or not u.is_alive:
				continue
			var d20_mods: Dictionary = u.profile_data.get("d20_modifiers", {})
			if d20_mods.has(check_tag):
				var v := int(d20_mods[check_tag])
				if v > best_tag_mod:
					best_tag_mod = v
					best_tag_source = "%s_%s" % [uid, check_tag.to_upper()]
			if uid == campaign.lead_id and d20_mods.has("all_risk_checks"):
				var all_v := int(d20_mods["all_risk_checks"])
				mods.append(D20Resolver.make_modifier("%s_ALL_GAMBLES" % uid, all_v))
		if best_tag_mod != 0:
			mods.append(D20Resolver.make_modifier(best_tag_source, best_tag_mod))

	var pushes: Array[Dictionary] = []
	for p in cfg.get("push_options", []):
		if typeof(p) != TYPE_DICTIONARY:
			continue
		var pid := String(p.get("id", "PUSH"))
		pushes.append(
			D20Resolver.make_push_option(
				pid,
				int(p.get("bonus", 2)),
				String(p.get("cost_type", "ROOM_EXPOSURE")),
				int(p.get("cost_value", 1)),
				selected_push_ids.has(pid)
			)
		)

	return {
		"check_id": String(cfg.get("check_id", "%s_%s" % [encounter_id, choice_id])),
		"actor_id": campaign.lead_id if campaign != null else "PROTAGONIST",
		"trigger_category": D20Resolver.TRIGGER_OPSEC_SOCIAL,
		"target_dc": target_dc,
		"modifiers": mods,
		"push_options": pushes,
		"costly_cost_type": "ROOM_EXPOSURE",
		"costly_cost_value": 1,
	}


func resolve_choice(
	encounter_id: String,
	choice_id: String,
	campaign: CampaignState,
	forced_d20_roll: int = -1,
	selected_push_ids: Array[String] = []
) -> Dictionary:
	var enc := get_encounter(encounter_id)
	if enc.is_empty():
		return {"ok": false, "reason": "UNKNOWN_ENCOUNTER"}
	var choice := _find_choice(encounter_id, choice_id)
	if choice.is_empty():
		return {"ok": false, "reason": "UNKNOWN_CHOICE"}

	var req_salvage := int(choice.get("requires_salvage", 0))
	if campaign != null and req_salvage > 0 and campaign.salvage_count < req_salvage:
		return {"ok": false, "reason": "INSUFFICIENT_SALVAGE"}

	var d20_result: Dictionary = {}
	var outcome_text := String(choice.get("outcome_text", ""))
	var effects: Dictionary = choice.get("effects", {})

	if choice.has("d20_check"):
		var req := build_choice_d20_request(encounter_id, choice_id, campaign, selected_push_ids)
		d20_result = d20_resolver.resolve(req, forced_d20_roll, event_logger)
		var tier := String(d20_result.get("outcome", D20Resolver.OUTCOME_HARD_FAIL))
		var outcomes_map: Dictionary = choice.get("outcomes", {})
		var tier_block: Dictionary = outcomes_map.get(tier, {})
		outcome_text = String(tier_block.get("outcome_text", outcome_text))
		effects = tier_block.get("effects", {})

		# Apply push costs on d20
		if campaign != null:
			for cost in d20_result.get("push_costs", []):
				if String(cost.get("cost_type", "")) == "ROOM_EXPOSURE":
					campaign.room_exposure += int(cost.get("cost_value", 1))

	var applied := _apply_effects(effects, campaign)
	if campaign != null and not campaign.completed_npc_encounter_ids.has(encounter_id):
		campaign.completed_npc_encounter_ids.append(encounter_id)

	var report := {
		"ok": true,
		"encounter_id": encounter_id,
		"choice_id": choice_id,
		"tone": String(choice.get("tone", "OPSEC_CLEAN")),
		"outcome_text": outcome_text,
		"d20_result": d20_result,
		"applied_effects": applied,
	}
	event_logger.record(
		EventLogger.EVT_NPC_ENCOUNTER,
		campaign.lead_id if campaign != null else "PROTAGONIST",
		report
	)
	return report


func _apply_effects(effects: Dictionary, campaign: CampaignState) -> Dictionary:
	var summary := {
		"salvage_delta": 0,
		"exposure_delta": 0,
		"leaked_names": [] as Array[String],
		"sold_intel_flags": [] as Array[String],
		"revealed_mortal_name": "",
		"recruited_companion_id": "",
		"granted_items": {} as Dictionary,
	}
	if campaign == null or effects.is_empty():
		return summary

	var s_delta := int(effects.get("salvage_delta", 0))
	if s_delta != 0:
		campaign.salvage_count = maxi(0, campaign.salvage_count + s_delta)
		summary["salvage_delta"] = s_delta

	var e_delta := int(effects.get("exposure_delta", 0))
	if e_delta != 0:
		campaign.room_exposure = maxi(0, campaign.room_exposure + e_delta)
		summary["exposure_delta"] = e_delta

	var g_items: Dictionary = effects.get("grant_items", {})
	for item_k in g_items.keys():
		var qty := int(g_items[item_k])
		campaign.add_item(String(item_k), qty)
		summary["granted_items"][String(item_k)] = qty

	if bool(effects.get("leak_protagonist_name", false)):
		var lead_unit: CombatUnit = campaign.party_units.get(campaign.lead_id, null)
		var real_name := lead_unit.get_display_name() if lead_unit != null else campaign.lead_id
		campaign.leak_name(real_name)
		summary["leaked_names"].append(real_name)

	for flag_v in effects.get("sold_intel_flags", []):
		var f := String(flag_v)
		campaign.record_sold_intel(f)
		summary["sold_intel_flags"].append(f)
		event_logger.record_sold_intel(f, campaign.lead_id, {"source": "NPC_ENCOUNTER"})

	var sample_delta := int(effects.get("mimic_voice_samples_delta", 0))
	if sample_delta > 0:
		var samples: Dictionary = campaign.floor_knowledge.get("mimic_voice_samples", {})
		samples[campaign.lead_id] = int(samples.get(campaign.lead_id, 0)) + sample_delta
		campaign.floor_knowledge["mimic_voice_samples"] = samples

	var reveal_av := String(effects.get("reveal_mortal_name_avatar", ""))
	if not reveal_av.is_empty():
		campaign.learn_mortal_name(reveal_av)
		summary["revealed_mortal_name"] = reveal_av

	var rec_id := String(effects.get("recruit_companion_id", ""))
	if not rec_id.is_empty():
		var rec_res := campaign.recruit_companion(rec_id)
		if bool(rec_res.get("ok", false)):
			summary["recruited_companion_id"] = rec_id

	var doubt_delta := int(effects.get("doubt_delta_party", 0))
	if doubt_delta != 0:
		var allies: Array[String] = []
		for uid in campaign.party_order:
			if uid != campaign.lead_id:
				allies.append(uid)
		if doubt_delta > 0:
			campaign.psychology.apply_doubt_spike(allies, doubt_delta, "NPC_OPSEC_LEAK", event_logger)
		else:
			for aid in allies:
				var prof := campaign.psychology.get_profile(aid)
				if prof != null:
					prof.apply_doubt_delta(-absi(doubt_delta), "NPC_OPSEC_CLEAN")
		campaign.psychology.sync_all_to_units(campaign.party_units)

	return summary


func _find_choice(encounter_id: String, choice_id: String) -> Dictionary:
	var enc := get_encounter(encounter_id)
	for c in enc.get("choices", []):
		if typeof(c) == TYPE_DICTIONARY and String(c.get("choice_id", "")) == choice_id:
			return c
	return {}
